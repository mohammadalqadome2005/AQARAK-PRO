"""Real Supabase demo authentication and read-only REST checks, without printing credentials or tokens."""
import json,re,urllib.request,urllib.error
from pathlib import Path
root=Path(__file__).resolve().parents[1]
js=(root/"aqarak-cloud.js").read_text()
base,key=re.search(r'const base="([^"]+)", key="([^"]+)"',js).groups()
import os
accounts=json.loads(os.environ.get("AQARAK_TEST_ACCOUNTS") or "{}")

def req(path,body=None,token=None):
    h={"apikey":key,"Content-Type":"application/json"}
    if token:h["Authorization"]="Bearer "+token
    data=None if body is None else json.dumps(body).encode()
    try:
        with urllib.request.urlopen(urllib.request.Request(base+path,data=data,headers=h),timeout=25) as r:
            raw=r.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"{path.split('?')[0]} HTTP {e.code}") from None
catalog=req("/rest/v1/aqarak_demo_catalog?id=eq.1&select=revision,payload")
assert catalog and "properties" in catalog[0]["payload"]
print("PASS public catalog HTTPS",flush=True)
assert set(accounts)=={"manager","employee","accountant","admin","customer"},"BLOCKED: Configure private AQARAK_TEST_ACCOUNTS CI secret for all five roles; public connection passed, password authentication not tested"
assert all(isinstance(a,dict) and all(isinstance(a.get(k),str) and a[k] for k in ("username","email","password")) for a in accounts.values()),"Invalid private account configuration"
failures=[]
for role in ["manager","employee","accountant","admin","customer"]:
    account=accounts[role]
    session=None
    try:
        session=req("/auth/v1/token?grant_type=password",{"email":account["email"],"password":account["password"]})
        token=session["access_token"]
        meta=session["user"]["app_metadata"]
        assert meta["aqarak_demo"] is True and meta["aqarak_username"]==account["username"] and meta["aqarak_role"]==role
        print(f"PASS {role} password authentication",flush=True)
        data=req("/rest/v1/rpc/aqarak_demo_read",{"p_revision":-1},token)
        assert isinstance(data["revision"],int) and data["revision"]>=0 and isinstance(data["payload"],dict)
        unchanged=req("/rest/v1/rpc/aqarak_demo_read",{"p_revision":data["revision"]},token)
        assert isinstance(unchanged["revision"],int)
        payload=data["payload"]
        assert payload["_scope"]==role
        assert all("password" not in a for a in payload["accounts"])
        if role=="customer":
            assert len(payload["accounts"])==1 and not payload["owners"] and not payload["expenses"]
            assert all(c.get("account")==meta["aqarak_username"] for c in payload["customers"])
            assert all("employee_commission" not in d for d in payload["deals"])
        elif role=="employee":
            assert len(payload["accounts"])==1 and not payload["expenses"] and not payload["goals"]
            assert all(d["employee_id"]==payload["accounts"][0]["id"] for d in payload["deals"])
        elif role=="accountant":
            assert not payload["crm"] and not payload["requests"] and not payload["documents"] and not payload["appointments"]
            assert all("phone" not in o for o in payload["owners"])
        elif role=="admin":
            assert not payload["customers"] and not payload["deals"] and not payload["payments"] and not payload["owners"]
            assert all("owner_id" not in p for p in payload["properties"])
            assert isinstance(payload["_integrity"],list)
        print(f"PASS {role} cloud read and least-privilege scope",flush=True)
        # An impossible revision must be rejected before any update.
        result=req("/rest/v1/rpc/aqarak_demo_commit",{"p_expected_revision":-1,"p_payload":data["payload"]},token)
        assert result["conflict"] is True and result["revision"]>=0
        print(f"PASS {role} stale revision rejected",flush=True)
    except Exception as e:
        failures.append((role,type(e).__name__,str(e) if isinstance(e,RuntimeError) else "assertion or transport failed"))
    finally:
        if session and session.get("access_token"):
            try:req("/auth/v1/logout?scope=local",{},session["access_token"])
            except Exception:pass
for role,kind,reason in failures:print(f"FAIL {role}: {kind}: {reason}",flush=True)
assert not failures,f"{len(failures)} role checks failed"
