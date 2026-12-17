"""Browser to disposable PostgreSQL: real RPCs, fixture authentication only."""
import ast,json,os,re,threading
from pathlib import Path
from http.server import SimpleHTTPRequestHandler,ThreadingHTTPServer
from playwright.sync_api import sync_playwright,expect
import psycopg
from psycopg.types.json import Jsonb
assert os.environ.get("AQ_FIXTURE_DB")=="aqarak_expansion_test"
root=Path(__file__).resolve().parents[1]
os.chdir(root)
identities={"manager":(1,"fixture_manager","manager"),"employee":(2,"fixture_employee","employee"),"accountant":(3,"fixture_accountant","accountant"),"customer":(4,"fixture_customer","customer"),"admin":(5,"fixture_admin","admin"),"other":(6,"fixture_other","customer")}
class Handler(SimpleHTTPRequestHandler):
 def do_POST(self):
  if self.path!="/fixture/rpc": return self.send_error(404)
  try:
   data=json.loads(self.rfile.read(int(self.headers["Content-Length"])))
   with psycopg.connect(host="127.0.0.1",dbname="aqarak_expansion_test",user="postgres",password="fixture-only") as conn:
    conn.execute("set local role authenticated")
    conn.execute("select public.fixture_identity(%s,%s,%s)",identities[data["role"]])
    method=data["method"]
    if method=="read": query,args="select public.aqarak_workspace_read()",()
    elif method=="write": query,args="select public.aqarak_workspace_write(%s,%s)",(data["action"],Jsonb(data["data"]))
    elif method=="document": query,args="select public.aqarak_workspace_document(%s)",(data["id"],)
    elif method=="contactRead": query,args="select public.aqarak_contact_read(%s,%s)",(data.get("thread"),data.get("before"))
    elif method=="contactWrite": query,args="select public.aqarak_contact_write(%s,%s)",(data["action"],Jsonb(data["data"]))
    elif method=="contactAttachment": query,args="select public.aqarak_contact_attachment(%s)",(data["id"],)
    elif method=="callRead": query,args="select public.aqarak_call_read()",()
    elif method=="aiHistory": query,args="select public.aqarak_ai_history(%s)",(data.get("id"),)
    elif method=="aiHistorySave": query,args="select public.aqarak_ai_history_save(%s,%s,%s,%s)",(data.get("id"),data["question"],data["answer"],data["source"])
    elif method=="aiMetrics": query,args="select public.aqarak_ai_metrics()",()
    elif method=="callWrite": query,args="select public.aqarak_call_write(%s,%s)",(data["action"],Jsonb(data["data"]))
    else: raise ValueError("unknown fixture RPC")
    result=conn.execute(query,args).fetchone()[0]
   code=200
  except Exception as ex:
   code=400;result={"error":str(ex)}
  body=json.dumps(result).encode();self.send_response(code);self.send_header("Content-Type","application/json");self.send_header("Content-Length",str(len(body)));self.end_headers();self.wfile.write(body)
server=ThreadingHTTPServer(("127.0.0.1",0),Handler)
threading.Thread(target=server.serve_forever,daemon=True).start()
url=f"http://127.0.0.1:{server.server_port}/"
fixture=json.loads((root/"tests/synthetic-ui-fixture.json").read_text())
html,count=re.subn(r"const seed=\{[^\n]*?\};(?=let db=structuredClone)",lambda _:"const seed="+json.dumps(fixture,ensure_ascii=False,separators=(",",":"))+";",(root/"index.html").read_text(),count=1)
assert count==1
source=ast.parse((root/"tests/workspace_browser.py").read_text())
stub=next(ast.literal_eval(n.value) for n in source.body if isinstance(n,ast.Assign) and any(isinstance(t,ast.Name) and t.id=="stub" for t in n.targets))
extra="""
workspaceRead:async()=>fixtureRPC({method:'read'}),
workspaceWrite:async(action,data)=>fixtureRPC({method:'write',action,data}),
workspaceDocument:async id=>fixtureRPC({method:'document',id}),
aiHistory:async id=>fixtureRPC({method:"aiHistory",id,role}),
aiHistorySave:async(id,question,answer,source)=>fixtureRPC({method:"aiHistorySave",id,question,answer,source,role}),
aiMetrics:async()=>fixtureRPC({method:"aiMetrics",role}),
generalAI:async data=>{window.lastFixtureAI=data;return {answer:"Fixture response to file",source:"general-model"}},
callRead:async()=>fixtureRPC({method:"callRead",role}),
callWrite:async(action,data)=>fixtureRPC({method:"callWrite",action,data,role}),
contactRead:async(thread=null,before=null)=>fixtureRPC({method:'contactRead',thread,before,role}),
contactWrite:async(action,data)=>fixtureRPC({method:'contactWrite',action,data,role}),
contactAttachment:async id=>fixtureRPC({method:'contactAttachment',id,role}),
"""
stub=stub.replace("restore:async",extra+"restore:async",1)
# Closure role variable is provided by the existing fixture transport.
stub=stub.replace("workspaceRead:async()=>fixtureRPC({method:'read'})","workspaceRead:async()=>fixtureRPC({method:'read',role})").replace("fixtureRPC({method:'write',action,data})","fixtureRPC({method:'write',action,data,role})").replace("fixtureRPC({method:'document',id})","fixtureRPC({method:'document',id,role})")
stub+="\nasync function fixtureRPC(data){const r=await fetch('/fixture/rpc',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)});const j=await r.json();if(!r.ok)throw Error(j.error);return j}"
with sync_playwright() as p:
 browser=p.chromium.launch(args=["--use-fake-device-for-media-stream","--use-fake-ui-for-media-stream"])
 for role in ["manager","accountant","customer","employee","admin"]:
  context=browser.new_context(viewport={"width":1440,"height":900},service_workers="block",accept_downloads=True)
  page=context.new_page();page.route("**/aqarak-cloud.js",lambda route:route.fulfill(status=200,content_type="application/javascript",body=stub));page.route("https://**/*",lambda r:r.abort());page.route(url,lambda route:route.fulfill(status=200,content_type="text/html; charset=utf-8",body=html))
  page.goto(url);page.wait_for_function("typeof aqCloud !== 'undefined' && !aqStarting");page.evaluate("(r)=>aqCloud._testLogin(r)",role)
  entry=page.locator("[data-workspace-entry] [data-workspace-operations]");dialog=page.locator("#modal")
  if role=="admin":
   assert entry.count()==0
  else:
   entry.click();expect(dialog.get_by_text("Independent investment",exact=True)).to_be_visible()
   if role=="manager":
    dialog.get_by_role("button",name="تعديل المشروع",exact=True).click()
    dialog.locator("[name=description]").fill("Updated through browser")
    dialog.get_by_role("button",name="حفظ",exact=True).click()
    expect(dialog).not_to_be_visible()
    entry.click();expect(dialog.get_by_text("Updated through browser",exact=False)).to_be_visible()
    with page.expect_download() as d: dialog.get_by_role("button",name="Excel",exact=True).click()
    file=d.value.path();assert file.read_bytes()[:2]==b"PK"
    expect(dialog.get_by_text("تقويم الأقساط",exact=True)).to_be_visible()
    expect(dialog.get_by_text("مؤشرات الأداء",exact=True)).to_be_visible()
    with page.expect_download() as recv: dialog.get_by_role("button",name="CSV المقبوضات",exact=True).click()
    assert recv.value.path().read_bytes().startswith(b"\xef\xbb\xbf")
   if role=="accountant":
    dialog.get_by_role("button",name="تسجيل مقبوض",exact=True).click()
    dialog.locator("[name=amount]").fill("1.001")
    dialog.get_by_role("button",name="حفظ",exact=True).click();expect(dialog).not_to_be_visible()
    entry.click();expect(dialog.get_by_text("Independent investment",exact=True)).to_be_visible()
    assert page.evaluate("async()=>Number((await aqCloud.workspaceRead()).investments[0].paid)") == 22.124
   if role=="customer":
    with page.expect_download() as d: dialog.get_by_role("button",name="fixture.pdf",exact=False).click()
    assert d.value.path().read_bytes()==b"%PDF-1.4\n"
    assert dialog.get_by_role("button",name="إرفاق مستند",exact=True).count()==0
   if role=="employee": assert dialog.get_by_role("button",name="تسجيل مقبوض",exact=True).count()==0
  if role=="manager":
   dialog.evaluate("el=>el.close()")
   page.evaluate("go('agentAI')")
   page.locator("[data-aq-general-ai] button").click()
   expect(page.locator("#aq-ai-saved")).to_contain_text("Fixture prompt")
   page.locator("#aq-ai-metrics").click()
   expect(page.locator("#aq-general-status")).to_contain_text("ضمن صلاحيات الحساب")
   page.locator("#aq-general-input").fill("Summarize this fixture")
   page.locator("#aq-ai-file").set_input_files({"name":"fixture.txt","mimeType":"text/plain","buffer":b"synthetic file contents"})
   page.locator("#aq-general-consent").check();page.locator("#aq-general-send").click()
   expect(page.locator("#aq-general-history")).to_contain_text("Fixture response to file")
   page.wait_for_function("window.lastFixtureAI.messages.at(-1).content.includes('synthetic file contents')")
   expect(page.locator("#aq-ai-saved")).to_contain_text("Summarize this fixture")
   print("PASS AI history browser/database with consented fixture-model response",flush=True)
  if role in ["customer","employee"]:
   dialog.evaluate("el=>el.close()")
   page.locator("[data-workspace-entry] button").nth(1).click()
   dialog.get_by_role("button",name="Fixture enquiry",exact=False).click()
   expect(dialog.get_by_text("Hello from client",exact=True)).to_be_visible()
   if role=="customer":
    dialog.locator("textarea").fill("Browser message to employee")
    dialog.get_by_role("button",name="إرسال",exact=True).click()
    expect(dialog.get_by_text("Browser message to employee",exact=True)).to_be_visible()
   else:
    expect(dialog.get_by_text("Browser message to employee",exact=True)).to_be_visible()
    with page.expect_download() as d: dialog.get_by_role("button",name="test.pdf",exact=True).click()
    assert d.value.path().read_bytes()==b"%PDF-1.4\n"
   print("PASS private messaging browser/database:",role,flush=True)
  print("PASS workspace browser/database:",role,flush=True);context.close()
 # Independent browser sessions exchange actual SDP over the fixture PostgreSQL RPC.
 peers=[]
 for role in ["customer","employee"]:
  context=browser.new_context(viewport={"width":1440,"height":900},service_workers="block",permissions=["camera","microphone"])
  page=context.new_page();page.route("**/aqarak-cloud.js",lambda route:route.fulfill(status=200,content_type="application/javascript",body=stub));page.route("https://**/*",lambda r:r.abort());page.route(url,lambda route:route.fulfill(status=200,content_type="text/html; charset=utf-8",body=html))
  page.goto(url);page.wait_for_function("typeof aqCloud !== 'undefined' && !aqStarting");page.evaluate("(r)=>aqCloud._testLogin(r)",role)
  page.locator("[data-workspace-entry] button").nth(1).click()
  peers.append((context,page))
 caller,callee=peers[0][1],peers[1][1]
 caller.locator("#modal").get_by_role("button",name="Fixture enquiry",exact=False).click()
 caller.locator("#modal").get_by_role("button",name="مكالمة مرئية",exact=True).click()
 callee.locator("#modal").get_by_role("button",name="المكالمات",exact=True).click()
 callee.locator("#modal").get_by_role("button",name="قبول",exact=True).click(timeout=20000)
 for page in [caller,callee]:
  page.wait_for_function("""()=>{const v=document.querySelectorAll('#aq-call-host video')[1];return v?.srcObject?.getVideoTracks().some(t=>t.readyState==='live')&&v?.srcObject?.getAudioTracks().some(t=>t.readyState==='live')&&v.readyState>=2}""",timeout=30000)
 caller.locator("#modal").get_by_role("button",name="إنهاء",exact=True).click()
 callee.wait_for_function("!document.querySelectorAll('#aq-call-host video')[1]?.srcObject",timeout=15000)
 print("PASS two browser WebRTC audio/video media and hangup (synthetic devices, local network)",flush=True)
 for context,page in peers: context.close()
 browser.close()
server.shutdown()
