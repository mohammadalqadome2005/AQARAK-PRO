"""Browser tests against the exact Git checkout; no production writes."""
from pathlib import Path
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
import threading, json
from playwright.sync_api import sync_playwright, expect
ROOT=Path(__file__).resolve().parents[1]
import os
os.chdir(ROOT)
server=ThreadingHTTPServer(("127.0.0.1",0),SimpleHTTPRequestHandler)
threading.Thread(target=server.serve_forever,daemon=True).start()
url=f"http://127.0.0.1:{server.server_port}/"
roles=["manager","employee","accountant","admin","customer"]
# Stub only the cloud transport. Actual page, seed, views, navigation and CSS are unmodified.
stub="""window.AqarakCloud={make(opts){let signed=false;return {
restore:async()=>null,catalog:async()=>({revision:1,payload:{properties:[],areas:[],documents:[]}}),
login:async()=>{throw Error('Use isolated browser test session')},
isSignedIn:()=>signed,hasPending:()=>false,changed:()=>{},flush:async()=>{},pull:async()=>true,
logout:async()=>{},pending:()=>null,
_testLogin(r){signed=true;const a=db.accounts.find(x=>x.role===r&&x.active);if(!a)throw Error('missing demo account');db=structuredClone(aqInitial);refreshRelations();etl();token=a.username;role=r;page='home';return load()}
}}}"""
with sync_playwright() as p:
 browser=p.chromium.launch()
 for width,height in [(1440,900),(390,844),(360,800)]:
  for role in roles:
   context=browser.new_context(viewport={"width":width,"height":height},service_workers="block")
   page=context.new_page()
   errors=[]
   page.on("pageerror",lambda e: errors.append(str(e)))
   page.route("**/aqarak-cloud.js",lambda route:route.fulfill(status=200,content_type="application/javascript",body=stub))
   page.route("https://**/*",lambda route:route.abort())
   page.goto(url,wait_until="domcontentloaded")
   page.locator("#login").wait_for()
   assert page.locator("#login-user").evaluate("(e)=>parseFloat(getComputedStyle(e).fontSize)>=16")
   assert page.locator(".sign-in").evaluate("(e)=>getComputedStyle(e).backgroundColor==='rgb(255, 159, 67)'")
   if role=="manager":
    assert page.locator(".access").evaluate("(e)=>getComputedStyle(e,'::before').backgroundImage.includes('premium-villa-1.svg')")
    assert page.locator(".access-form").evaluate("(e)=>getComputedStyle(e).backdropFilter.includes('blur')")
    assert page.locator(".access").evaluate("(e)=>getComputedStyle(e).backgroundColor==='rgb(22, 22, 22)' && getComputedStyle(e,'::after').animationName==='auth-mist-drift'")
    assert page.locator(".access-form").evaluate("(e)=>getComputedStyle(e).boxShadow.includes('rgba(232, 189, 118')")
    page.locator("#login-user").fill("invalid-user")
    assert page.locator("#login-user").evaluate("(e)=>getComputedStyle(e).borderTopColor==='rgb(255, 159, 67)'")
    page.emulate_media(reduced_motion="reduce")
    assert page.locator(".access").evaluate("(e)=>getComputedStyle(e,'::after').animationName==='none'")
    page.emulate_media(reduced_motion="no-preference")
    assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 2")
    page.locator("#login-pass").fill("invalid-password")
    page.locator(".passwrap button").click()
    assert page.locator("#login-pass").get_attribute("type")=="text"
    page.locator(".passwrap button").click()
    page.locator(".sign-in").click()
    expect(page.locator("#login #err")).to_contain_text("Use isolated browser test session",timeout=10000)
    expect(page.locator(".sign-in")).to_be_enabled()
    page.locator(".access-form button[onclick='registerView()']").click()
    page.locator("#reg").wait_for()
    assert page.locator("#signup-email").evaluate("(e)=>parseFloat(getComputedStyle(e).fontSize)>=16")
    assert page.locator(".register-shell").evaluate("(e)=>getComputedStyle(e,'::before').backgroundImage.includes('premium-villa-1.svg')")
    assert page.locator(".register-card .card.login").evaluate("(e)=>getComputedStyle(e).backdropFilter.includes('blur')")
    assert page.locator("#reg > button").evaluate("(e)=>getComputedStyle(e).backgroundColor==='rgb(255, 159, 67)'")
    assert page.locator(".register-shell").evaluate("(e)=>getComputedStyle(e,'::after').animationName==='auth-mist-drift'")
    page.locator("#signup-email").fill("qa@example.net")
    assert page.locator("#signup-email").evaluate("(e)=>getComputedStyle(e).borderTopColor==='rgb(255, 159, 67)'")
    page.locator("#reg [name=name]").fill("Synthetic QA")
    page.locator("#reg [name=username]").fill("qa_glass")
    page.locator("#reg [name=password]").fill("ExamplePass123")
    page.locator("#reg [name=confirm_password]").fill("DifferentPass123")
    page.locator("#reg input[type=checkbox]").check()
    page.locator("#reg details summary").click()
    assert page.locator("#staff-invite").is_visible()
    page.locator("#reg > button").click()
    assert "غير متطابقتين" in page.locator("#reg #err").inner_text()
    assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 2")
    page.locator(".register-card button[onclick='login()']").click()
    page.locator("#login").wait_for()
    print(f"PASS glass login and signup {width}x{height}",flush=True)
   page.evaluate("(r)=>aqCloud._testLogin(r)",role)
   assert page.locator('link[href="./assets/premium-v3.css"]').count()==1
   assert page.locator('script[src="./assets/premium-v3.js"]').count()==1
   if role!="customer":
    page.locator(f'.v3-dashboard[data-role="{role}"]').wait_for()
    assert page.locator(".v3-metric").count()==4
    assert page.locator(".v3-page-search input").is_visible()
   if role=="customer":
    page.locator(".v3-store-filters").wait_for()
    page.locator(".cw-customer-nav").wait_for()
    assert page.locator(".v3-store-filters").count()==1
    assert page.locator(".cw-customer-nav button").count()==4
    for key in ["favorites","requests","account","home"]:
     page.locator(f'.cw-customer-nav button[data-section="{key}"]').click()
     assert page.locator(f'.cw-customer-nav button[data-section="{key}"]').get_attribute("aria-current")=="page"
   else:
    page.locator(".cw-nav",).wait_for(state="attached")
    assert page.locator(".v3-dashboard").get_attribute("data-role")==role
    assert page.locator(".v3-metric").count()==4
    assert page.locator(".v3-page-search").count()==1
    assert page.locator(".cw-nav > .cw-link").count()=={"manager":6,"employee":5,"accountant":4,"admin":3}[role]
    assert page.evaluate("new Set(cwRoleGroups(role).flatMap(g=>g[2]).concat(allowed('notifications')?['notifications']:[])).size===new Set(rolePages[role]).size")
    if width<=850:
     page.locator(".mobilebar button").last.click()
     assert page.locator(".cw-nav").is_visible()
    for dest in page.evaluate("rolePages[role]"):
     page.evaluate("(k)=>go(k)",dest)
     assert page.evaluate("page")==dest, (role,dest)
     assert page.locator("#main").count()==1
     if page.evaluate("cwRoleGroups(role).some(g=>g[2].includes(page)&&g[2].length>1)"):
      assert page.locator("#main > .v3-tabs button[aria-current=page]").count()==1
    if role in ["admin","manager"]:
     page.evaluate("go('accounts')")
     assert page.locator(".v3-account-tabs").count()==1
     page.locator(".v3-account-tabs button").nth(1).click()
     assert page.locator("#accountform").is_visible()
    if role in ["manager","employee"]:
     if role=="employee":
      page.evaluate("go('deals');openForm('deal',db.properties.find(p=>p.offer==='sale'&&p.status==='available').id)")
      assert page.locator("#edit [name=customer_name]").is_visible()
      assert page.locator("#edit [name=customer_id]").count()==0
      before=page.evaluate("({customers:db.customers.length,deals:db.deals.length})")
      page.locator("#edit [name=customer_name]").fill("عميل اختبار اصطناعي")
      page.locator("#edit [name=customer_phone]").fill("invalid")
      page.locator("#edit button").first.click()
      expect(page.locator("#edit #err")).to_contain_text("رقم هاتف صالح")
      assert page.evaluate("({customers:db.customers.length,deals:db.deals.length})")==before
      page.locator("#edit [name=customer_phone]").fill("0799999001")
      page.locator("#edit button").first.click()
      expect(page.locator("dialog")).not_to_be_visible()
      assert page.evaluate("db.customers.length")==before["customers"]+1
      assert page.evaluate("db.deals.length")==before["deals"]+1
      assert page.evaluate("db.deals.at(-1).customer_id===db.customers.at(-1).id&&db.deals.at(-1).customer==='عميل اختبار اصطناعي'")
      page.evaluate("openForm('deal',db.properties.find(p=>p.offer==='rent'&&p.status==='available').id)")
      page.locator("#edit [name=customer_name]").fill("عميل اختبار اصطناعي")
      page.locator("#edit [name=customer_phone]").fill("0799999001")
      page.locator("#edit [name=end_date]").fill("2099-12-31")
      page.locator("#edit button").first.click()
      expect(page.locator("dialog")).not_to_be_visible()
      assert page.evaluate("db.customers.length")==before["customers"]+1
      assert page.evaluate("db.deals.length")==before["deals"]+2
      assert page.evaluate("db.deals.at(-1).kind==='rent'&&db.deals.at(-1).customer_id===db.customers.at(-1).id")
      print(f"PASS manual buyer and tenant, validation and reuse {width}",flush=True)
     page.evaluate("go('properties')")
     page.locator(".v3-view-toggle button").nth(1).click()
     assert page.locator("#propgrid.v3-office-list").count()==1
     page.locator("#search").fill("عمان")
     page.evaluate("go('home');go('properties')")
     assert page.locator("#search").input_value()=="عمان"
    page.evaluate("go('home')")
   assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 2"),f"Horizontal overflow {role} {width}"
   assert page.evaluate("getComputedStyle(document.documentElement).getPropertyValue('--v3-forest').trim()==='#0f172a'")
   assert not errors,(role,width,errors)
   print(f"PASS {role} {width}x{height}",flush=True)
   context.close()
 browser.close()
server.shutdown()
