"""Real hosted staging Auth/RPC/browser smoke acceptance; never production. Require rendered role dashboard after Auth."""
import json, os, re, subprocess, threading, urllib.request
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

ROOT = Path(__file__).resolve().parents[1]
STAGE = "https://obsmjccfwsmsrothrkcz.supabase.co"
PUB = "sb_publishable_tZ5d5Xrlb7eUCrxAyKX3ag_DH2TnmG4"
PROD = "zfqrrrnaoqpfiaslpfby.supabase.co"
ORIGIN = "http://127.0.0.1:4173/"
def json_request(url, token, body=None):
    req = urllib.request.Request(url, data=None if body is None else json.dumps(body).encode(), headers={"Authorization": "Bearer " + token, "Content-Type":"application/json"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)
assert os.environ.get("GITHUB_REF") == "refs/heads/feature/aqarak-expansion-phase1"
subprocess.run(["python",str(ROOT/"scripts/prepare_staging.py")],check=True)
dist=ROOT/"dist"
stream_only=os.environ.get("AQARAK_STREAM_ONLY")=="true"
# Refuse any credential broker outside the exact isolated project / CI branch.
oidc=json_request(os.environ["ACTIONS_ID_TOKEN_REQUEST_URL"]+"&audience=aqarak-staging-e2e",os.environ["ACTIONS_ID_TOKEN_REQUEST_TOKEN"])["value"]
credentials=json_request(STAGE+"/functions/v1/aqarak-qa-ci",oidc,{})["credentials"]
del oidc
assert all(v["username"]=="fixture_"+k for k,v in credentials.items())
class Quiet(SimpleHTTPRequestHandler):
    def __init__(self,*a,**kw): super().__init__(*a,directory=str(dist),**kw)
    def log_message(self,*a): pass
server=ThreadingHTTPServer(("127.0.0.1",4173),Quiet)
threading.Thread(target=server.serve_forever,daemon=True).start()
try:
    with sync_playwright() as p:
        browser=p.chromium.launch(args=["--use-fake-device-for-media-stream","--use-fake-ui-for-media-stream"])
        def login(role,media=False):
            context=browser.new_context(viewport={"width":1440,"height":900},service_workers="block",accept_downloads=True,permissions=["camera","microphone"] if media else [])
            context.route("https://"+PROD+"/**",lambda r:r.abort())
            page=context.new_page()
            page.goto(ORIGIN,wait_until="domcontentloaded")
            page.wait_for_function("typeof aqCloud !== 'undefined' && !aqStarting",timeout=60000)
            page.evaluate("login()")
            c=credentials[role]
            # Never turn on traces or screenshots, nor print login input errors.
            try:
                page.locator("#login-user").fill(c["username"])
                page.locator("#login-pass").fill(c["password"])
                page.locator(".sign-in").click()
                page.wait_for_function("name=>aqCloud.isSignedIn() && current()?.username===name",arg=c["username"],timeout=45000)
                page.wait_for_function("()=>!!document.querySelector('#main, .storefront main')",timeout=15000)
            except Exception:
                context.close()
                raise RuntimeError("Hosted browser login failed for "+role) from None
            assert page.evaluate("current().role")==("customer" if role=="other" else role)
            print("PASS real hosted browser Auth:",role,flush=True)
            return context,page
        for role in (("manager",) if stream_only else ("manager","employee","accountant","customer","admin","other")):
            context,page=login(role)
            entry=page.locator("[data-workspace-entry] [data-workspace-operations]")
            dialog=page.locator("#modal")
            if role=="admin":
                assert entry.count()==0
            else:
                entry.click()
                expect(dialog).to_be_visible()
                page.wait_for_function("()=>!document.querySelector('#modal')?.innerText.includes('جارٍ التحميل')",timeout=30000)
                actual=page.evaluate("async()=>await aqCloud.workspaceRead()")
                assert isinstance(actual,dict)
                if role in ("manager","accountant"):
                    expect(dialog.get_by_text("مؤشرات الأداء",exact=True)).to_be_visible()
                if role in ("customer","employee","other"):
                    assert dialog.get_by_role("button",name="تسجيل مقبوض",exact=True).count()==0
                if role=="manager":
                    with page.expect_download() as d:
                        dialog.get_by_role("button",name="Excel",exact=True).click()
                    assert d.value.path().read_bytes()[:2]==b"PK"
            print("PASS hosted role workspace:",role,flush=True)
            if role=="manager":
                dialog.evaluate("el=>el.close()")
                page.evaluate("go('agentAI')")
                page.locator("[data-aq-general-ai] button").click()
                page.locator("#aq-ai-metrics").click()
                expect(page.locator("#aq-general-status")).to_contain_text("ضمن صلاحيات الحساب",timeout=20000)
                page.locator("#aq-general-input").fill("Reply with only the result of 6 times 7.")
                page.locator("#aq-general-consent").check()
                with page.expect_response(lambda r:r.url.endswith("/functions/v1/aqarak-general-ai") and r.request.method=="POST",timeout=60000) as ai:
                    page.locator("#aq-general-send").click()
                assert ai.value.ok and "application/x-ndjson" in ai.value.headers.get("content-type","")
                print("PASS actual browser consumes streamed provider response",flush=True)
                expect(page.locator("#aq-general-history")).to_contain_text("42",timeout=60000)
                expect(page.locator("#aq-ai-saved")).to_contain_text("Reply with only",timeout=30000)
                print("PASS real provider via browser and saved history",flush=True)
            context.close()
        if not stream_only:
            # Actual private chat and media signaling via hosted Supabase; mock devices on same CI machine.
            a,caller=login("customer",True)
            b,callee=login("employee",True)
            for page in (caller,callee):
                page.locator("[data-workspace-entry] button").nth(1).click()
                page.locator("#modal").get_by_role("button",name="Fixture chat",exact=False).click(timeout=30000)
            stamp="Hosted browser acceptance "+os.environ["GITHUB_RUN_ID"]
            caller.locator("#modal textarea").fill(stamp)
            caller.locator("#modal").get_by_role("button",name="إرسال",exact=True).click()
            expect(caller.locator("#modal").get_by_text(stamp,exact=True)).to_be_visible(timeout=30000)
            expect(callee.locator("#modal").get_by_text(stamp,exact=True)).to_be_visible(timeout=30000)
            print("PASS actual hosted realtime browser chat",flush=True)
            caller.locator("#modal").get_by_role("button",name="مكالمة مرئية",exact=True).click()
            callee.locator("#modal").get_by_role("button",name="المكالمات",exact=True).click()
            callee.locator("#modal").get_by_role("button",name="قبول",exact=True).click(timeout=30000)
            for page in (caller,callee):
                page.wait_for_function("""()=>{const v=document.querySelectorAll('#aq-call-host video')[1];return v?.srcObject?.getVideoTracks().some(t=>t.readyState==='live')&&v?.srcObject?.getAudioTracks().some(t=>t.readyState==='live')&&v.readyState>=2}""",timeout=40000)
            caller.locator("#modal").get_by_role("button",name="إنهاء",exact=True).click()
            callee.wait_for_function("!document.querySelectorAll('#aq-call-host video')[1]?.srcObject",timeout=20000)
            print("PASS actual hosted signaling + synthetic browser audio/video",flush=True)
            a.close();b.close();browser.close()
        else:
            browser.close()
finally:
    server.shutdown()
