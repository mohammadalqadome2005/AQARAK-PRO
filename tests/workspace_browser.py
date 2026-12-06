"""Browser tests against the exact Git checkout; no production writes."""
from pathlib import Path
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
import threading, json, re, time
from playwright.sync_api import sync_playwright, expect
ROOT=Path(__file__).resolve().parents[1]
# Verify the six visually reviewed local backup photos and their attribution.
photo_index=json.loads((ROOT/"assets/property-photo-index.js").read_text().strip().removeprefix("window.aqPhotoIndex=").removesuffix(";"))
for kind,pid in {"شقة":"111","فيلا":"373","منزل":"30","أرض":"133","مكتب":"45","محل":"183"}.items():
    photo=photo_index[pid]
    assert photo["type"]==kind
    image=(ROOT/photo["file"]).read_bytes()
    assert image[:4]==b"RIFF" and image[8:12]==b"WEBP"
    assert photo["url"].startswith("https://commons.wikimedia.org/") and photo["credit"]
print("PASS six curated local backup photographs and credits",flush=True)

import os
os.chdir(ROOT)
server=ThreadingHTTPServer(("127.0.0.1",0),SimpleHTTPRequestHandler)
threading.Thread(target=server.serve_forever,daemon=True).start()
url=f"http://127.0.0.1:{server.server_port}/"
# Only the isolated local browser receives the synthetic fixture.
fixture=json.loads((ROOT/"tests/synthetic-ui-fixture.json").read_text())
public_html=(ROOT/"index.html").read_text()
bootstrap="const seed="+json.dumps(fixture,ensure_ascii=False,separators=(",",":"))+";"
local_html,count=re.subn(r"const seed=\{[^\n]*?\};(?=let db=structuredClone)",lambda _:bootstrap,public_html,count=1)
assert count==1,"Synthetic fixture injection failed"
roles=["manager","employee","accountant","admin","customer"]
# Stub only the cloud transport. Actual page, seed, views, navigation and CSS are unmodified.
stub="""window.AqarakCloud={make(opts){let signed=false;return {
restore:async()=>null,catalog:async()=>({revision:1,payload:{properties:[],areas:[],documents:[]}}),
login:async()=>{throw Error('Use isolated browser test session')},
isSignedIn:()=>signed,hasPending:()=>false,changed:()=>{},flush:async()=>{},pull:async()=>true,
logout:async()=>{},pending:()=>null,
_testLogin(r){signed=true;const a=db.accounts.find(x=>x.role===r&&x.active);if(!a)throw Error('missing demo account');db=structuredClone(aqInitial);db._scope=r;db._nextIds=Object.fromEntries(Object.entries(db).filter(([k,v])=>Array.isArray(v)).map(([k,v])=>[k,Math.max(0,...v.map(x=>Number(x.id)||0))]));db.accounts=db.accounts.map(({password,...x})=>x);if(r==='employee'){db.accounts=db.accounts.filter(x=>x.id===a.id);db.deals=db.deals.filter(x=>x.employee_id===a.id);db.payments=db.payments.filter(x=>db.deals.some(d=>d.id===x.deal_id));db.payouts=db.payouts.filter(x=>x.employee_id===a.id);db.expenses=[];db.goals=[];db.audit=[]}if(r==='admin'){db._integrity=[];db.properties=db.properties.map(({owner,owner_id,office_id,...x})=>x);for(const k of ['owners','customers','deals','payments','payouts','expenses','appointments','requests','crm','documents','goals','campaigns','history','favorites','notices'])db[k]=[]}if(r==='accountant'){db.properties=db.properties.filter(x=>db.deals.some(d=>d.property_id===x.id));db.customers=db.customers.filter(x=>db.deals.some(d=>d.customer_id===x.id));db.owners=db.owners.filter(x=>db.properties.some(p=>p.owner_id===x.id)).map(({phone,...x})=>x);db.accounts=db.accounts.filter(x=>x.id===a.id||['employee','manager'].includes(x.role));for(const k of ['appointments','requests','crm','documents','goals','campaigns','history','favorites','notices','audit'])db[k]=[]}if(r==='customer'){db.accounts=db.accounts.filter(x=>x.id===a.id);db.customers=db.customers.filter(x=>x.account===a.username);db.deals=db.deals.filter(x=>db.customers.some(c=>c.id===x.customer_id));db.payments=db.payments.filter(x=>db.deals.some(d=>d.id===x.deal_id));db.properties=db.properties.filter(x=>x.status==='available'||db.deals.some(d=>d.property_id===x.id)).map(({owner,owner_id,office_id,...x})=>x);for(const k of ['owners','payouts','expenses','appointments','crm','documents','goals','campaigns','history','notices','audit'])db[k]=[];db.requests=db.requests.filter(x=>x.username===a.username);db.favorites=db.favorites.filter(x=>x.username===a.username)}refreshRelations();etl();token=a.username;role=r;page='home';return load()}
}}}"""
def assert_header_layout(header):
 # Shared dark surface, no abrupt image edge, and no overlapping visible groups.
 assert header.evaluate("""h=>{const s=getComputedStyle(h),b=h.getBoundingClientRect(),groups=[...h.children].filter(e=>e.getClientRects().length&&e.getBoundingClientRect().width>0&&e.getBoundingClientRect().height>0);const boxes=groups.map(e=>e.getBoundingClientRect());return !s.backgroundImage.includes('url(')&&s.borderBottomColor==='rgb(240, 75, 20)'&&boxes.every((r,i)=>r.left>=b.left-1&&r.right<=b.right+1&&boxes.every((q,j)=>i===j||r.right<=q.left+1||q.right<=r.left+1||r.bottom<=q.top+1||q.bottom<=r.top+1))}""")
 assert header.locator("button").evaluate_all("""els=>els.filter(e=>e.getClientRects().length).every(e=>e.getBoundingClientRect().height>=44&&getComputedStyle(e).color==='rgb(245, 247, 248)')""")
 
def assert_store_header(page):
 header=page.locator(".store-header")
 assert_header_layout(header)
 assert header.locator(".v3-status").count()==0
 if page.evaluate("role")=="customer":
  assert header.locator(".store-access-button,.aq-store-logout").count()==0
 else:
  assert header.locator(".store-header-actions .store-access-button").is_visible()
 assert header.locator(".store-header-actions .v7-install").is_visible()
 assert header.evaluate("""h=>{const b=h.getBoundingClientRect(),l=h.querySelector('.darna-lockup').getBoundingClientRect(),i=h.querySelector('.darna-lockup img').getBoundingClientRect(),a=h.querySelector('.store-header-actions').getBoundingClientRect();return Math.abs((b.left+b.width/2)-(l.left+l.width/2))<3 && i.width>=60 && (innerWidth<=700 || a.right<=l.left) && h.scrollWidth<=h.clientWidth+2}""")
 
def assert_office_header(page):
 header=page.locator("#app > .aq-office-header")
 assert_header_layout(header)
 assert header.locator(".v3-status").count()==0
 assert header.locator(".aq-office-logout,button[onclick='logout()']").count()==0
 assert header.locator(".profile .aq-profile-name").is_visible()
 assert header.locator(".cw-top-tools .v7-install").is_visible()
 assert header.locator(".v3-page-search input").is_visible()
 assert header.evaluate("""h=>{const b=h.getBoundingClientRect(),l=h.querySelector('.darna-lockup').getBoundingClientRect(),i=h.querySelector('.darna-lockup img').getBoundingClientRect(),p=h.querySelector('.profile').getBoundingClientRect(),t=h.querySelector('.cw-top-tools').getBoundingClientRect();return Math.abs((b.left+b.width/2)-(l.left+l.width/2))<3 && i.width>=60 && (innerWidth<=900 || (p.right<=l.left && t.left>=l.right)) && h.scrollWidth<=h.clientWidth+2}""")
 assert page.evaluate("document.documentElement.scrollWidth<=window.innerWidth+2")

def assert_clean_branding(page):
 for label in ["Premium Workspace", "AQARAK PRO V7", "AQARAK PRO · V7", "GitHub Pages", "نسخة عرض · بيانات غير حقيقية", "بيانات النسخة التجريبية"]:
  assert page.get_by_text(label,exact=False).count()==0, label


def assert_export_formats(page, role):
 import csv, io, zipfile, xml.etree.ElementTree as ET
 ns={"s":"http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
 kinds=["finance","report","properties"] if role=="manager" else ["finance"]
 for kind in kinds:
  dest={"finance":"finance","report":"analytics","properties":"home"}[kind]
  page.evaluate("(dest)=>go(dest)",dest)
  page.wait_for_function("(k)=>document.querySelectorAll('[data-export-kind='+k+']').length===3",arg=kind)
  d=page.evaluate("(k)=>aqExportData(k)",kind)
  expected=page.evaluate("""k=>k==='finance'?db.payments.length+db.payouts.length+db.expenses.length:k==='report'?aqReportDeals().length:jordanRows().length""",kind)
  assert d["lang"]=="ar" and len(d["rows"])==expected
  assert d["columns"] and d["summary"]
  if kind=="finance":
   assert len(d["columns"])==9
   assert d["summary"][-1][1]==round(sum(float(r[8] or 0) for r in d["rows"]),2)
   assert d["rows"]==sorted(d["rows"],key=lambda r:r[0],reverse=True)
  for fmt in ["csv","xlsx"]:
   with page.expect_download() as event:
    page.evaluate("([k,f])=>aqExport(k,f)",[kind,fmt])
   download=event.value
   assert download.suggested_filename.endswith("."+fmt)
   raw=Path(download.path()).read_bytes()
   if fmt=="csv":
    assert raw.startswith(b"\xef\xbb\xbf") and b"\r\n" in raw
    rows=list(csv.reader(io.StringIO(raw.decode("utf-8-sig"),newline="")))
    assert rows[0]==[c["label"] for c in d["columns"]]
    assert len(rows)==expected+1 and all(len(r)==len(d["columns"]) for r in rows)
    if kind=="finance" and d["rows"]:
     assert float(rows[1][8])==d["rows"][0][8]
   else:
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
     assert z.testzip() is None
     for name in z.namelist():
      ET.fromstring(z.read(name))
     wb=ET.fromstring(z.read("xl/workbook.xml"))
     assert [e.attrib["name"] for e in wb.findall("s:sheets/s:sheet",ns)]==["الملخص","التفاصيل"]
     sh=ET.fromstring(z.read("xl/worksheets/sheet2.xml"))
     assert sh.find("s:sheetViews/s:sheetView",ns).attrib["rightToLeft"]=="1"
     assert sh.find("s:sheetViews/s:sheetView/s:pane",ns).attrib["state"]=="frozen"
     assert sh.find("s:autoFilter",ns) is not None
     records=sh.findall("s:sheetData/s:row",ns)
     assert len(records)==expected+1
     assert [e.text for e in records[0].findall("s:c/s:is/s:t",ns)]==[c["label"] for c in d["columns"]]
     if kind=="finance" and d["rows"]:
      assert float(records[1].find("s:c[@r='I2']/s:v",ns).text)==d["rows"][0][8]
      assert records[1].find("s:c[@r='A2']/s:v",ns) is not None
  page.evaluate("(k)=>aqExport(k,'pdf')",kind)
  report=page.locator(".aq-export-report")
  assert report.is_visible()
  assert report.locator("thead th").count()==len(d["columns"])
  assert report.locator("tbody tr").count()==max(1,expected)
  assert report.locator("colgroup col").count()==len(d["columns"])
  assert report.evaluate("""e=>{const t=e.querySelector('table'),cs=[...t.querySelectorAll('col')];return e.getBoundingClientRect().width>=1120&&Math.abs(cs.reduce((n,c)=>n+parseFloat(c.style.width),0)-100)<.1&&cs.some(c=>parseFloat(c.style.width)>15)}""")
  assert report.locator("td[data-kind=money],td[data-kind=date],td[data-kind=integer]").evaluate_all("""els=>els.every(e=>getComputedStyle(e).whiteSpace==='nowrap'&&getComputedStyle(e).wordBreak==='normal'&&e.scrollWidth<=e.clientWidth+2)""")
  assert report.locator("td[data-kind=text]").evaluate_all("""els=>els.every(e=>getComputedStyle(e).overflowWrap==='normal'&&getComputedStyle(e).wordBreak==='normal')""")
  page.emulate_media(media="print")
  assert report.locator("thead").evaluate("e=>getComputedStyle(e).display==='table-header-group'")
  assert report.evaluate("""e=>getComputedStyle(e).minWidth==='0px'&&document.querySelector('#aq-export-page-size').sheet.cssRules[0].style.size==='a4 landscape'""")
  pdf=page.pdf(prefer_css_page_size=True,print_background=True)
  page.emulate_media(media="screen")
  dimensions=re.findall(rb"/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]",pdf)
  assert dimensions and all(float(w)>float(h) for w,h in dimensions),("Every PDF page must be landscape",dimensions)
  assert page.locator(".aq-export-tools").is_visible()
  assert pdf.startswith(b"%PDF-") and len(pdf)>3000
  if expected>80:
   assert len(re.findall(rb"/Type\s*/Page\b",pdf))>1,"Long report PDF lost pagination"
  page.locator("#modal").evaluate("e=>e.close()")
  print(f"PASS {role} {kind} CSV, real XLSX and paginated PDF ({expected} rows)",flush=True)
 if role=="manager":
  page.evaluate("go('finance')")
  first=page.evaluate("db.payments[0]?.date?.slice(0,7)||'2000-01'")
  page.locator("#aq-fin-month").fill(first)
  assert page.evaluate("(m)=>aqExportData('finance').rows.every(r=>r[0].startsWith(m))",first)
  assert page.evaluate("""()=>aqExportCSV({columns:[{label:'X'}],rows:[['=1+1'],[-12.5],['a,"b"']]}).includes("'\u003d1+1")""")
  page.evaluate("go('home')")
  page.locator(".aq-lang-control").click()
  expect(page.locator("html")).to_have_attribute("dir","ltr")
  assert page.evaluate("aqExportData('properties').columns[0].label")== "Property ID"
  page.locator(".aq-lang-control").click()
  expect(page.locator("html")).to_have_attribute("dir","rtl")

screens=ROOT/"visual-checks"
screens.mkdir(exist_ok=True)
with sync_playwright() as p:
 browser=p.chromium.launch()
 # Verify the unmodified public shell before injecting test fixtures.
 public_context=browser.new_context(service_workers="block",color_scheme="light")
 public_page=public_context.new_page()
 public_errors=[]
 public_page.on("pageerror",lambda e: public_errors.append(str(e)))
 public_page.route("**/aqarak-cloud.js",lambda route:route.fulfill(status=200,content_type="application/javascript",body=stub))
 public_page.route("https://**/*",lambda route:route.abort())
 public_page.goto(url,wait_until="domcontentloaded")
 public_page.locator("#login").wait_for()
 assert public_page.evaluate("db.accounts.length===0 && db.customers.length===0 && db.owners.length===0 && db.deals.length===0 && db.payments.length===0")
 public_page.locator(".browse").click()
 public_page.locator(".v3-store-filters").wait_for()
 assert_store_header(public_page)
 assert not public_errors,public_errors
 print("PASS public shell starts without private bootstrap data",flush=True)
 public_context.close()
 for width,height in [(1440,900),(390,844),(360,800)]:
  for role in roles:
   context=browser.new_context(viewport={"width":width,"height":height},service_workers="block",color_scheme="dark")
   page=context.new_page()
   errors=[]
   page.on("pageerror",lambda e: errors.append(str(e)))
   page.route("**/aqarak-cloud.js",lambda route:route.fulfill(status=200,content_type="application/javascript",body=stub))
   page.route("https://**/*",lambda route:route.abort())
   page.route(url,lambda route:route.fulfill(status=200,content_type="text/html; charset=utf-8",body=local_html))
   page.goto(url,wait_until="domcontentloaded")
   page.locator("#login").wait_for()
   assert_clean_branding(page)
   assert page.locator(".aq-auth-brand").inner_text().startswith("عقارك")
   assert page.locator(".aq-auth-brand img").evaluate("(e)=>e.complete&&e.naturalWidth>0")
   page.mouse.move(width-1,height-1)
   page.wait_for_function("""()=>{const e=document.querySelector('.v7-install');if(!e)return false;const s=getComputedStyle(e);return s.color==='rgb(255, 255, 255)' && s.backgroundColor==='rgb(169, 45, 19)' && e.getBoundingClientRect().height>=44}""",timeout=5000)
   assert page.locator(".v7-install").evaluate("(e)=>getComputedStyle(e).color===\'rgb(255, 255, 255)\' && getComputedStyle(e).backgroundColor===\'rgb(169, 45, 19)\' && e.getBoundingClientRect().height>=44")
   assert page.locator("#login-user").evaluate("(e)=>parseFloat(getComputedStyle(e).fontSize)>=16")
   assert page.locator(".aq-theme-mode,.aq-theme-label").count()==0
   assert page.locator("#aq-theme").count()==0
   assert page.evaluate("aqThemeMode()==='dark' && getComputedStyle(document.documentElement).colorScheme==='dark'")
   page.evaluate("localStorage.setItem('aqarak-theme','light')")
   page.reload(wait_until="domcontentloaded")
   page.locator("#login").wait_for()
   assert page.evaluate("document.documentElement.classList.contains('aq-dark') && aqThemeMode()==='dark'")
   page.emulate_media(color_scheme="light")
   expect(page.locator("html")).to_have_class(re.compile(r"\baq-dark\b"))
   page.emulate_media(color_scheme="dark")
   expect(page.locator("html")).to_have_class(re.compile(r"\baq-dark\b"))
   page.locator(".aq-lang-control").click()
   expect(page.locator("#login .sign-in")).to_have_text("Sign in")
   expect(page.locator("#login-user")).to_have_attribute("placeholder","Username or email")
   expect(page.locator("html")).to_have_attribute("dir","ltr")
   page.locator(".aq-lang-control").click()
   expect(page.locator("#login .sign-in")).to_have_text("دخول إلى النظام")
   expect(page.locator("html")).to_have_attribute("dir","rtl")
   assert page.locator(".aq-architecture-model").evaluate("(e)=>e.complete&&e.naturalWidth>0")
   assert page.locator(".aq-architecture-model").get_attribute("src")=="assets/brand/login-scene.webp"
   assert page.locator(".aq-auth-brand img").get_attribute("src")=="assets/brand/logo-full.webp"
   assert page.locator(".access").evaluate("(e)=>getComputedStyle(e,'::before').animationName==='aq-cover-drift'&&getComputedStyle(e,'::before').backgroundSize==='cover'")
   page.emulate_media(reduced_motion="reduce")
   assert page.locator(".access").evaluate("(e)=>getComputedStyle(e,'::before').animationName==='none'")
   page.emulate_media(reduced_motion="no-preference")
   if width==1440:
    assert page.locator(".access-panel").evaluate("(e)=>e.getBoundingClientRect().left>document.querySelector('.access-brand').getBoundingClientRect().left")

   if role=="manager": page.screenshot(path=str(screens/f"login-dark-{width}.png"),animations="disabled")
   assert page.locator(".sign-in").evaluate("(e)=>getComputedStyle(e).backgroundColor==='rgb(240, 75, 20)'")
   if role=="manager":
    assert page.locator(".access").evaluate("(e)=>getComputedStyle(e,'::before').backgroundImage.includes('login-scene.webp') && getComputedStyle(e,'::before').backgroundSize==='cover'")
    assert page.locator(".access-form").evaluate("(e)=>getComputedStyle(e).backdropFilter.includes('blur')")
    page.locator("#login-user").fill("invalid-user")
    page.locator("#login-pass").fill("invalid-password")
    page.locator(".passwrap button").click()
    assert page.locator("#login-pass").get_attribute("type")=="text"
    page.locator(".passwrap button").click()
    page.locator(".sign-in").click()
    expect(page.locator("#login #err")).to_contain_text("Use isolated browser test session",timeout=10000)
    expect(page.locator(".sign-in")).to_be_enabled()
    page.locator(".access-form button[onclick='registerView()']").click()
    page.locator("#reg").wait_for()
    assert_clean_branding(page)
    assert page.locator("#signup-email").evaluate("(e)=>parseFloat(getComputedStyle(e).fontSize)>=16")
    page.locator(".v7-password-toggle").click()
    assert page.locator("#reg [name=password]").get_attribute("type")=="text"
    page.locator(".v7-password-toggle").click()
    assert page.locator(".register-shell").evaluate("(e)=>getComputedStyle(e,'::before').backgroundImage.includes('login-scene.webp') && getComputedStyle(e,'::before').backgroundSize==='cover'")
    assert page.locator(".register-card .card.login").evaluate("(e)=>getComputedStyle(e).backdropFilter.includes('blur')")
    page.locator("#signup-email").fill("qa@example.net")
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
   # Measure rendering on the isolated fixture; excludes real network/auth latency.
   started=time.perf_counter()
   page.evaluate("(r)=>aqCloud._testLogin(r)",role)
   page.locator(".v3-dashboard" if role!="customer" else ".v3-store-filters").wait_for()
   assert_clean_branding(page)
   assert page.get_by_text("عقارك",exact=True).count()>0
   elapsed=round((time.perf_counter()-started)*1000)
   assert elapsed<5000,(role,width,"workspace render budget",elapsed)
   print(f"PERF workspace {role} {width}x{height}: {elapsed}ms",flush=True)
   assert page.locator('link[href="./assets/premium-v3.css"]').count()==1
   assert page.locator('script[src="./assets/premium-v3.js"]').count()==1
   if role!="customer":
    page.locator(f'.v3-dashboard[data-role="{role}"]').wait_for()
    assert_office_header(page)
    page.evaluate("aqCloudStatus('synced','تم الحفظ السحابي')")
    assert_office_header(page)
    assert page.locator(".v3-metric").count()==4
    assert page.locator(".v7-role-banner").count()==1
    assert page.locator(".aq-role-ring").count()==1
    assert page.locator(".darna-lockup img").get_attribute("src")=="assets/brand/logo-emblem.webp"
    assert page.locator(".v7-notice-count").count()==1
    assert page.evaluate("db.accounts.every(a=>!(\"password\" in a))")
    assert page.locator(f'.v41-analytics-grid[data-role="{role}"]').count()==1
    assert page.locator(".v3-metric").first.evaluate("(e)=>getComputedStyle(e).backgroundColor==='rgb(52, 72, 84)'")
    if role in ["manager","accountant"]:
     page.locator(".v7-finance select").select_option("3")
     assert page.locator(".v7-finance svg circle").count()==6
     assert page.locator(".v7-finance-kpis > div").count()==3
     page.locator(".v41-control").first.click()
     assert page.locator(".v3-bar-group").count()==3
     page.locator(".v41-control").last.click()
     assert page.locator(".v3-bar-group").count()==12
    assert page.locator(".v3-page-search input").is_visible()
   if role=="customer":
    page.locator(".v3-store-filters").wait_for()
    page.locator(".cw-customer-nav").wait_for()
    assert_store_header(page)
    assert page.locator(".store-header .aq-store-logout").count()==0
    assert page.locator(".cw-customer-profile .aq-customer-logout").count()==1
    assert page.locator(".v3-store-filters").count()==1
    assert page.locator(".store-slide-img").count()==6
    assert page.locator(".store-controls button").count()==0
    assert page.locator(".store-controls .slide-dot").count()==6
    assert page.evaluate("storeSlides[0].image.includes('1600596542815-ffad4c1539a9')")
    page.wait_for_function("""()=>{const h=document.querySelector('.store-hero'),i=h.querySelector('.current'),r=h.getBoundingClientRect();return r.height>=innerHeight-115&&i.offsetWidth>=h.clientWidth-2&&i.offsetHeight>=h.clientHeight-2&&getComputedStyle(i).objectFit==='cover'&&getComputedStyle(i).opacity==='1'}""")
    assert page.evaluate("storePlaying")
    for i,kind in enumerate(["فيلا","منزل","أرض","شقة","محل","مكتب"]):
     page.evaluate("(i)=>chooseSlide(i)",i)
     assert page.locator(".store-slide-img.current").count()==1
     assert page.locator(".store-hero h1").inner_text()==["مساحتك القادمة تبدأ من هنا","مساحات تناسب حياتك","خيارات أكثر، بميزانية تناسبك"][i%3]
     assert page.locator(".store-description").inner_text()==page.evaluate("storeSlides[storeIndex].desc")
     page.locator(".store-hero-actions button").first.click()
     assert page.locator("#aq-type").input_value()==kind
    page.locator("#aq-type").select_option("")
    page.emulate_media(reduced_motion="reduce")
    page.wait_for_function("!storePlaying && storeTimer===0")
    page.wait_for_function("getComputedStyle(document.querySelector('.store-slide-img.current')).animationName==='none'")
    page.emulate_media(reduced_motion="no-preference")
    page.evaluate("chooseSlide(0)")
    print(f"PASS six full-cover hero categories, filter action and reduced motion {width}",flush=True)
    assert page.locator(".aq-reference-rail .aq-filters").count()==1
    cards=page.locator("#publicgrid .property")
    page.wait_for_function("""()=>{const rgb=s=>s.match(/[\\d.]+/g).slice(0,3).map(n=>{const v=Number(n)/255;return v<=.04045?v/12.92:((v+.055)/1.055)**2.4});const lum=s=>rgb(s).reduce((n,v,i)=>n+v*[.2126,.7152,.0722][i],0);const ratio=(a,b)=>(Math.max(lum(a),lum(b))+.05)/(Math.min(lum(a),lum(b))+.05);const card=document.querySelector('#publicgrid .property'),unit=document.querySelector('#publicgrid .unit-price');if(!card||!unit)return false;const elements=[unit,card.querySelector('.property-details'),card.querySelector('.cw-card-extra>summary'),card.querySelector('.v3-detail-button'),card.querySelector('.favorite-btn'),card.querySelector('button[id^=request-]')];return elements.every(e=>{if(!e)return false;const s=getComputedStyle(e),bg=e.tagName==='BUTTON'?s.backgroundColor:getComputedStyle(e.closest('.property')).backgroundColor;return ratio(s.color,bg)>=4.5})}""")
    page.wait_for_function("""()=>{const card=document.querySelector('#publicgrid .property'),d=card?.querySelector('.v3-detail-button'),r=card?.querySelector('button[id^=request-]'),f=card?.querySelector('.favorite-btn');if(!d||!r||!f)return false;return [d,r].every(e=>getComputedStyle(e).backgroundColor==='rgb(240, 75, 20)')&&getComputedStyle(f).backgroundColor==='rgb(39, 35, 39)'}""")
    print(f"PASS original orange and dark buttons with readable text {width}",flush=True)
    print(f"PASS property secondary text and action contrast >= 4.5:1 {width}",flush=True)
    page.wait_for_function("""()=>{const bar=document.querySelector('#aq-compare-bar'),head=document.querySelector('.store-results'),card=document.querySelector('#publicgrid .property');return bar&&head&&card&&bar.parentElement===head&&bar.getBoundingClientRect().bottom<=card.getBoundingClientRect().top+2&&getComputedStyle(bar).backgroundColor==='rgb(39, 35, 39)'&&getComputedStyle(bar.querySelector('button:not(.secondary)')).backgroundColor==='rgb(240, 75, 20)'&&bar.querySelector('button:not(.secondary)').disabled}""")
    assert page.locator("#aq-compare-bar").count()==1
    print(f"PASS comparison above catalog with original orange and dark colors {width}",flush=True)
    assert page.evaluate("""()=>{const expected={'شقة':['1600210492486-724fe5c67fb0','1600607687939-ce8a6c25118c','1600566753086-00f18fb6b3ea'],'فيلا':['1600596542815-ffad4c1539a9','1564013799919-ab600027ffc6'],'منزل':['1570129477492-45c003edd2be','1600585154340-be6161a56a0c'],'أرض':['1500382017468-9049fed747ef'],'مكتب':['1497366754035-f200968a6e72'],'محل':['1441986300917-64674bd600d8']};return db.properties.every(p=>{const c=aqCategoryPhoto(p),ids=expected[p.type]||expected['منزل'];return c.source.includes(ids[Math.abs(Number(p.id)||0)%ids.length])&&c.backup.type===c.kind&&c.backup.file.endsWith('.webp')})}""")
    cards.locator(".photo img").evaluate_all("(els)=>els.forEach(e=>e.loading='eager')")
    page.wait_for_function("""()=>[...document.querySelectorAll('#publicgrid .photo img')].every(e=>e.complete&&e.naturalWidth>0&&!e.src.startsWith('data:image/svg'))""")
    assert cards.locator(".photo img").evaluate_all("""els=>els.every(e=>e.src.startsWith('data:image/')||e.src.endsWith(e.dataset.backup))""")
    print(f"PASS restored type-matched photographs and real local backups {width}",flush=True)
    original=cards.count()
    assert original>=4
    assert cards.evaluate_all("(els)=>new Set(els.map(e=>e.querySelector('button[id^=request-]').id)).size===els.length")
    if width>=1100:
     assert page.locator("#store-list > .cw-fold").count()==0
     for vw in [1440,1730,1155]:
      page.set_viewport_size({"width":vw,"height":height})
      try:
       page.wait_for_function("""()=>{const g=document.querySelector('#store-list'),r=g.querySelector('.aq-reference-rail').getBoundingClientRect(),a=[...g.querySelectorAll('#publicgrid .property')].map(e=>e.getBoundingClientRect());if(a.length<7||getComputedStyle(g.querySelector('#publicgrid')).display!=='contents')return false;const row=a.filter(c=>Math.abs(c.top-a[3].top)<3);return a.slice(0,3).every(c=>Math.abs(c.top-a[0].top)<3)&&row.length===4&&row.some(c=>Math.abs(c.left-r.left)<3&&Math.abs(c.width-r.width)<3&&c.top>=r.bottom-2)&&a[3].top>a[0].top}""")
      except Exception:
       print("CATALOG GEOMETRY",page.evaluate("""()=>[...document.querySelector('#store-list').children].map(e=>({name:e.className,display:getComputedStyle(e).display,rect:e.getBoundingClientRect().toJSON(),cards:e.id==='publicgrid'?[...e.querySelectorAll('.property')].slice(0,8).map(c=>c.getBoundingClientRect().toJSON()):null}))"""),flush=True)
       page.screenshot(path=str(screens/f"catalog-failure-{vw}.png"))
       raise
      print(f"PASS full four-card second row at {vw}",flush=True)
     page.set_viewport_size({"width":width,"height":height})
    title=cards.first.locator("h2").inner_text()
    page.locator("#publicsearch").fill(title)
    assert cards.count()>0
    assert all(title in t for t in cards.locator("h2").all_text_contents())
    page.locator("#publicsearch").fill("")
    assert cards.count()==original
    assert page.evaluate("document.documentElement.scrollWidth<=window.innerWidth+2")
    print(f"PASS catalog fills beneath filters without duplicates and search remains functional {width}",flush=True)
    assert page.locator(".aq-type-art img").count()>0
    assert page.locator(".cw-customer-nav button").count()==4
    assert page.locator(".v41-customer-stat").count()==3
    assert page.locator(".v7-customer-overview").count()==1
    assert page.locator(".v7-customer-card").count()==3
    # Comparison is intentionally inside the expandable property actions.
    page.locator("#publicgrid .property").first.locator(".actions details > summary").click()
    expect(page.locator('#publicgrid button[onclick^="aqCompare("]').first).to_be_visible()
    page.locator('#publicgrid button[onclick^="aqCompare("]').first.click()
    assert page.locator('#publicgrid button[onclick^="aqCompare("]').first.get_attribute("aria-pressed")=="true"
    page.locator('#publicgrid button[onclick^="aqCompare("]').first.click()
    assert page.locator('#publicgrid button[onclick^="aqCompare("]').first.get_attribute("aria-pressed")=="false"
    bar=page.locator("#aq-compare-bar")
    assert "0/5" in bar.inner_text()
    buttons=page.locator('#publicgrid button[onclick^="aqCompare("]')
    assert buttons.count()>=6
    for i in range(5):
     buttons.nth(i).evaluate("(e)=>e.click()")
     assert f"{i+1}/5" in bar.inner_text()
    buttons.nth(5).evaluate("(e)=>e.click()")
    assert page.evaluate("aqCompareIds.length")==5
    assert buttons.nth(5).get_attribute("aria-pressed")=="false"
    bar.locator("button:not(.secondary)").click()
    assert page.locator("dialog[open] tbody tr").count()==5
    page.locator("dialog[open] #aq-form button").click()
    buttons.nth(0).evaluate("(e)=>e.click()")
    assert "4/5" in bar.inner_text()
    buttons.nth(5).evaluate("(e)=>e.click()")
    assert "5/5" in bar.inner_text()
    bar.locator("button.secondary").click()
    assert "0/5" in bar.inner_text()
    assert bar.locator("button:not(.secondary)").is_disabled()
    assert page.evaluate("aqCompareIds.length===0")
    print(f"PASS five-property comparison limit, sixth rejection, table and clear {width}",flush=True)
    print(f"PASS customer overview and comparison toggle {width}",flush=True)
    page.locator(".v7-sort[data-kind=public] select").select_option("price-low")
    assert page.evaluate("(()=>{const a=aqV7SortProperties(db.properties,'public');return a.every((x,i)=>!i||a[i-1].price<=x.price)})()")
    page.locator(".v7-sort[data-kind=public] select").select_option("default")
    for key in ["favorites","requests","account","home"]:
     page.locator(f'.cw-customer-nav button[data-section="{key}"]').click()
     assert page.locator(f'.cw-customer-nav button[data-section="{key}"]').get_attribute("aria-current")=="page"
     if key=="account":
      exit_button=page.locator(".cw-customer-profile .aq-customer-logout")
      assert exit_button.is_visible()
      assert exit_button.evaluate("""e=>{const s=getComputedStyle(e);return s.backgroundColor==='rgb(240, 75, 20)'&&s.color==='rgb(13, 15, 17)'}""")
     else:
      assert not page.locator(".cw-customer-profile .aq-customer-logout").is_visible()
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
    exit_button=page.locator(".cw-nav > .aq-menu-logout")
    assert exit_button.is_visible()
    assert exit_button.evaluate("""e=>{const s=getComputedStyle(e);return e===e.parentElement.lastElementChild&&s.backgroundColor==='rgb(240, 75, 20)'&&s.color==='rgb(13, 15, 17)'&&e.getBoundingClientRect().height>=44}""")
    print(f"PASS orange logout in main menu {role} {width}",flush=True)
    for dest in page.evaluate("rolePages[role]"):
     page.evaluate("(k)=>go(k)",dest)
     assert page.evaluate("page")==dest, (role,dest)
     assert page.locator("#main").count()==1
     if dest=="agentAI":
      notes=page.locator("#main .ai-row small")
      assert notes.count()>0,(role,width,"No recommendation rows")
      assert notes.evaluate_all("""els=>els.every(e=>{const s=getComputedStyle(e);return s.color==='rgb(229, 238, 243)'&&Number(s.opacity)===1&&parseFloat(s.fontSize)>=13})"""),(role,width,"Unreadable recommendation notes")
      print(f"PASS recommendation details contrast {role} {width}",flush=True)
     assert page.locator("#main .muted:not(.aq-print *),#main .aq-sub:not(.aq-print *),#main .aq-lead small,#main .aq-day small").evaluate_all("""els=>els.filter(e=>e.getClientRects().length&&!e.closest('button[aria-pressed=true],button[aria-current=page]')).every(e=>{const s=getComputedStyle(e);return s.color==='rgb(229, 238, 243)'&&Number(s.opacity)===1})"""),(role,dest,width,"Secondary text color")

     if role=="admin" and dest=="schema":
      nodes=page.locator("#main .diagram span")
      assert nodes.count()==27
      assert page.locator("#main .diagram .center").count()==5
      assert nodes.evaluate_all("""els=>{function l(c){let a=c.match(/[\\d.]+/g).slice(0,3).map(Number).map(v=>{v/=255;return v<=.04045?v/12.92:((v+.055)/1.055)**2.4});return .2126*a[0]+.7152*a[1]+.0722*a[2]}return els.every(e=>{let s=getComputedStyle(e),x=l(s.color),y=l(s.backgroundColor);return (Math.max(x,y)+.05)/(Math.min(x,y)+.05)>=4.5&&s.backgroundColor==='rgb(240, 75, 20)'})}""")
      print(f"PASS Admin schema: all 27 labels readable, all relationship, fact and dimension labels uniformly orange {width}",flush=True)
     if page.evaluate("cwRoleGroups(role).some(g=>g[2].includes(page)&&g[2].length>1)"):
      assert page.locator("#main > .v3-tabs button[aria-current=page]").count()==1
    if role=="admin":
     # Exercise the deleted-actor fallback with an isolated browser fixture.
     page.evaluate("""async()=>{db.audit.unshift({id:999999,user_id:999999,action:'account_toggle',date:'2026-12-06T00:00:00Z',archived_actor_name:'Archived QA Actor'});await load();go('audit')}""")
     expect(page.locator("#main tbody")).to_contain_text("Archived QA Actor")
     assert page.evaluate("!db.accounts.some(a=>a.id===999999)")
     page.evaluate("async()=>{db.audit=db.audit.filter(a=>a.id!==999999);await load()}")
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
     page.locator(".v7-sort[data-kind=office] select").select_option("price-high")
     assert page.evaluate("(()=>{const a=aqV7SortProperties(db.properties,'office');return a.every((x,i)=>!i||a[i-1].price>=x.price)})()")
     page.locator(".v7-sort[data-kind=office] select").select_option("default")
     page.locator(".v3-view-toggle button").nth(1).click()
     assert page.locator("#propgrid.v3-office-list").count()==1
     page.locator("#search").fill("عمان")
     page.evaluate("go('home');go('properties')")
     assert page.locator("#search").input_value()=="عمان"
    page.evaluate("go('home')")
   # Verify page controls never expand the role's permitted navigation.
   if role!="customer":
    assert page.evaluate("(()=>{const old=page;for(const k of Object.keys(pages)){if(!allowed(k)){go(k);if(page!==old)return false}}return true})()")
    if role=="manager":
     page.evaluate("go('customers')")
     if page.locator(".v7-table-controls").count():
      controls=page.locator(".v7-table-controls").first
      controls.locator("input").fill("__no_matching_qa_record__")
      assert "لا توجد نتائج" in controls.inner_text()
      controls.locator("input").fill("")
     page.evaluate("go('home')")
   assert page.evaluate("""()=>{const l=rgb=>rgb.map(x=>x/255).map(v=>v<=.04045?v/12.92:((v+.055)/1.055)**2.4).reduce((s,v,i)=>s+v*[.2126,.7152,.0722][i],0);const fg=l([229,238,243]);return [[74,96,107],[73,107,113],[52,72,84]].every(bg=>(fg+.05)/(l(bg)+.05)>=4.5)}""")
   if role=="customer":
    assert page.locator("#publicgrid .property-details,#publicgrid .unit-price").evaluate_all("""els=>els.length>0&&els.every(e=>getComputedStyle(e).color==='rgb(229, 238, 243)')""")
   print(f"PASS readable secondary text in dark mode {role} {width}",flush=True)
   # Every role has the shared language/theme/assistant controls.
   assert page.locator(".aq-preferences").count()==1
   assert page.locator(".aq-theme-mode,.aq-theme-label").count()==0
   assert page.locator("#aq-theme").count()==0
   assert page.locator(".aq-open-assistant").is_visible()
   page.locator(".aq-open-assistant").click()
   expect(page.locator("#aq-assistant-dialog")).to_be_visible()
   page.locator("#aq-agent-question").fill("Hello")
   page.locator(".aq-agent-form button").click()
   expect(page.locator(".aq-agent-reply").last).to_contain_text("Hello!")
   page.locator("#aq-agent-question").fill("شو كلمة المرور")
   page.locator(".aq-agent-form button").click()
   expect(page.locator(".aq-agent-reply").last).to_contain_text("لا أعرض كلمات المرور")
   page.locator(".aq-agent-close").click()
   assert page.evaluate("aqLocalAssistantAnswer('كم عدد العقارات في عمان؟').length>15")
   assert page.evaluate("aqLocalAssistantAnswer('apartments in Amman under 70k').length>15")
   if role in ["customer","admin"]:
    assert "لا تتوفر" in page.evaluate("aqLocalAssistantAnswer('كم الإيرادات؟')") if role=="admin" else "ليست ضمن صلاحية" in page.evaluate("aqLocalAssistantAnswer('كم العمولة؟')")
   page.locator(".aq-lang-control").click()
   expect(page.locator("html")).to_have_attribute("dir","ltr")
   expect(page.locator(".aq-open-assistant")).to_have_text("Ask Aqarak")
   assert page.evaluate("document.documentElement.scrollWidth<=window.innerWidth+2"),(role,width,"English overflow")
   # Exercise the localized interface after rerendering each authorized page.
   assert page.evaluate("document.documentElement.lang")== "en"
   assert page.evaluate("""()=>[...document.querySelectorAll('.cw-nav .cw-link, .v3-quick button, .v3-metric .v3-muted, .aq-role-ring h2')].every(e=>!/[\\u0621-\\u064A]/.test(e.innerText))"""),(role,width,"Untranslated dashboard navigation")
   if role=="admin":
    assert "System control center" in page.locator(".v3-dashboard").inner_text()
    for phrase in ["Registered roles","Calculated locally","Account status","Data integrity","Users and invitations","Security and permissions","Activity log","Accounts by role"]:
     assert phrase in page.locator("#main").inner_text(),(phrase,width)
   if role!="customer":
    for dest in page.evaluate("rolePages[role]"):
     page.evaluate("(k)=>go(k)",dest)
     page.evaluate("()=>new Promise(r=>requestAnimationFrame(()=>r()))")
     assert page.evaluate("""()=>[...document.querySelectorAll('#main h1,#main .v3-tabs button,.cw-nav .cw-link')].every(e=>!/[\\u0621-\\u064A]/.test(e.innerText))"""),(role,dest,width,"Untranslated page heading/navigation")
    page.evaluate("go('home')")
   else:
    assert not page.locator("#publicgrid .property h2").first.evaluate(r"(e)=>/[\u0621-\u064A]/.test(e.textContent)")
   page.evaluate("notify('تم تحديث المقارنة')")
   expect(page.locator(".toast")).to_have_text("Comparison updated")
   page.evaluate("notify('تم تأكيد الحفظ السحابي')")
   expect(page.locator(".toast")).to_have_text("Cloud save confirmed")

   page.locator(".aq-lang-control").click()
   expect(page.locator("html")).to_have_attribute("dir","rtl")
   print(f"PASS bilingual preferences and scoped assistant {role} {width}",flush=True)
   # Fixed dark design must ignore both OS appearance and stale light preferences.
   selectors = [".v3-dashboard h1",".v3-metric strong",".v3-metric .v3-muted",".cw-nav .cw-link"] if role!="customer" else [".v7-customer-overview h2",".v7-customer-card strong","#publicgrid .property h2","#publicgrid .property .price"]
   snapshot = """sels=>sels.map(s=>{const e=document.querySelector(s);if(!e)return null;const c=getComputedStyle(e);return [c.fontFamily,c.fontSize,c.fontWeight,c.lineHeight,c.letterSpacing,c.color,c.backgroundColor]})"""
   before=page.evaluate(snapshot,selectors)
   for scheme in ["light","dark","light"]:
    page.emulate_media(color_scheme=scheme)
    assert page.evaluate("document.documentElement.classList.contains('aq-dark') && getComputedStyle(document.documentElement).colorScheme==='dark' && aqThemeMode()==='dark'")
    assert page.locator("#aq-theme,.aq-theme-mode,.aq-theme-label").count()==0
    assert page.evaluate(snapshot,selectors)==before,(role,width,"appearance changed")
    assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 2")
   page.screenshot(path=str(screens/f"{role}-dark-{width}.png"),animations="disabled")
   print(f"PASS locked dark appearance regardless of device settings {role} {width}",flush=True)
   assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 2"),f"Horizontal overflow {role} {width}"
   assert page.evaluate("getComputedStyle(document.documentElement).getPropertyValue('--v3-surface').trim()==='#344854'")
   if width==1440 and role in ["manager","accountant"]:
    assert_export_formats(page,role)
   elif width==390 and role=="manager":
    page.evaluate("go('finance')")
    page.locator("[data-export-kind=finance][data-export-format=pdf]").click()
    assert page.locator(".aq-export-tools").is_visible()
    assert page.locator(".aq-export-viewport").evaluate("e=>e.scrollWidth>e.clientWidth")
    assert page.locator(".aq-export-report").evaluate("e=>e.getBoundingClientRect().width>=1120")
    assert page.locator(".aq-export-report td[data-kind=money]").evaluate_all("els=>els.every(e=>getComputedStyle(e).whiteSpace==='nowrap')")
    page.screenshot(path=str(screens/"finance-pdf-mobile-preview.png"),animations="disabled")
    page.locator("#modal").evaluate("e=>e.close()")
    print("PASS mobile PDF preview scrolls without crushed columns",flush=True)
   elif width==1440:
    assert page.evaluate("""()=>{try{aqExportData('finance');return false}catch{return true}}""")
   assert not errors,(role,width,errors)
   print(f"PASS {role} {width}x{height}",flush=True)
   context.close()
 browser.close()
server.shutdown()
