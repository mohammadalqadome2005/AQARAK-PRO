"""Live synthetic account smoke test. No email sending expected. QA accounts are identified by a unique prefix for administrative cleanup."""
import json,re,secrets,urllib.request,urllib.error
from pathlib import Path
root=Path(__file__).resolve().parents[1]
base,key=re.search(r'const base="([^"]+)", key="([^"]+)"',(root/"aqarak-cloud.js").read_text()).groups()
html=(root/"index.html").read_text()
seed=json.JSONDecoder().raw_decode(html[html.index("const seed=")+len("const seed="):])[0]
def request(path,body,token=None):
    h={"apikey":key,"Content-Type":"application/json"}
    if token:h["Authorization"]="Bearer "+token
    try:
        with urllib.request.urlopen(urllib.request.Request(base+path,data=json.dumps(body).encode(),headers=h),timeout=25) as r:
            raw=r.read();return r.status,json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        return e.code,{}
def ok(path,body,token=None):
    status,data=request(path,body,token)
    assert 200<=status<300,(path.split("?")[0],status)
    return data
def signin(email,password):
    return ok("/auth/v1/token?grant_type=password",{"email":email,"password":password})
def verify(email,password,username,role):
    session=signin(email,password)
    # Fetch identity directly after fresh password authentication.
    req=urllib.request.Request(base+"/auth/v1/user",headers={"apikey":key,"Authorization":"Bearer "+session["access_token"]})
    with urllib.request.urlopen(req,timeout=25) as res:
        identity=json.load(res)
    assert identity["id"]==session["user"]["id"]
    meta=identity["app_metadata"]
    assert meta["aqarak_username"]==username and meta["aqarak_role"]==role
    token=session["access_token"]
    state=ok("/rest/v1/rpc/aqarak_demo_read",{"p_revision":-1},token)
    assert any(a["username"]==username and a["role"]==role and a["active"] for a in state["payload"]["accounts"])
    if role=="customer":
        assert any(a.get("account")==username for a in state["payload"]["customers"])
    ok("/auth/v1/logout",{},token)
    print("PASS "+role+" password login and cloud profile",flush=True)
prefix="qa_aqarak_"+secrets.token_hex(7)
print("QA_PREFIX "+prefix,flush=True)
def signup(suffix,invite="",role="customer"):
    u=prefix+suffix;e=u+"@example.net";pw=secrets.token_urlsafe(24)
    d=ok("/auth/v1/signup",{"email":e,"password":pw,"data":{"aqarak_signup":"customer_v1","username":u,"display_name":"Synthetic QA","invite_code":invite,"role":"admin"}})
    assert d.get("access_token"),"Signup did not return immediate session"
    # Signup response may precede trigger metadata. Verify fresh authenticated identity below.
    ok("/auth/v1/logout",{},d["access_token"])
    print("PASS "+role+" immediate signup",flush=True)
    verify(e,pw,u,role)
signup("_c")
admin=next(a for a in seed["accounts"] if a["username"]=="admin")
auth=signin("aqarak-admin@example.com",admin["password"]);token=auth["access_token"]
u=prefix+"_e";e=u+"@example.net"
code=ok("/rest/v1/rpc/aqarak_invite_staff",{"p_email":e,"p_username":u,"p_name":"Synthetic QA","p_role":"employee"},token)
assert isinstance(code,str) and len(code)==64
print("PASS staff invite issued",flush=True)
signup("_e",code,"employee")
status,_=request("/auth/v1/signup",{"email":prefix+"_x@example.net","password":secrets.token_urlsafe(24),"data":{"aqarak_signup":"customer_v1","username":prefix+"_x","display_name":"Synthetic QA","invite_code":code}})
assert status>=400
print("PASS reused invitation rejected",flush=True)
ok("/auth/v1/logout",{},token)
