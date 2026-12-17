"""Real frontend against isolated browser fixtures; no Supabase or external provider traffic."""
import ast
import json
import os
import re
import threading
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

root = Path(__file__).resolve().parents[1]
os.chdir(root)
server = ThreadingHTTPServer(("127.0.0.1", 0), SimpleHTTPRequestHandler)
threading.Thread(target=server.serve_forever, daemon=True).start()
url = f"http://127.0.0.1:{server.server_port}/"
fixture = json.loads((root / "tests/synthetic-ui-fixture.json").read_text())
bootstrap = "const seed=" + json.dumps(fixture, ensure_ascii=False, separators=(",", ":")) + ";"
html, count = re.subn(r"const seed=\{[^\n]*?\};(?=let db=structuredClone)", lambda _: bootstrap, (root / "index.html").read_text(), count=1)
assert count == 1
# Reuse the project's role fixture transport, adding only the new endpoints.
source = ast.parse((root / "tests/workspace_browser.py").read_text())
stub = next(ast.literal_eval(n.value) for n in source.body if isinstance(n, ast.Assign) and any(isinstance(t, ast.Name) and t.id == "stub" for t in n.targets))
extra = """
expansionRead:async()=>({projects:role==='manager'||role==='employee'?[{id:1,name:'Fixture project',location:'Amman',developer:'Fixture developer',units:[{id:10,title:'Fixture unit',price:100,status:'sold'}]}]:[],contracts:[{id:1,deal_id:100,kind:'investment',title:'Fixture contract',total:100,down_payment:0,start_date:'2026-12-01',end_date:null,archived_at:null,installments:[{id:1,sequence:1,due_date:'2027-01-01',amount:100,paid:20,receipts:[{id:10,amount:20,recorded_at:'2026-12-17'}]}]}]}),
expansionWrite:async(action,data)=>{window.fixtureExpansionWrite={action,data};return {id:1,replayed:false}},
generalAI:async data=>{window.fixtureAIRequest=data;return {answer:'Fixture model answer',source:'general-model'}},
"""
assert stub.count("restore:async") == 1
stub = stub.replace("restore:async", extra + "restore:async", 1)

with sync_playwright() as p:
    browser = p.chromium.launch(headless=True)
    for role in ["manager", "employee", "accountant", "admin", "customer"]:
        context = browser.new_context(viewport={"width": 1440, "height": 900}, service_workers="block")
        page = context.new_page()
        page.route("**/aqarak-cloud.js", lambda route: route.fulfill(status=200, content_type="application/javascript", body=stub))
        page.route("https://**/*", lambda route: route.abort())
        page.route(url, lambda route: route.fulfill(status=200, content_type="text/html; charset=utf-8", body=html))
        page.goto(url)
        page.wait_for_function("typeof aqCloud !== 'undefined' && !aqStarting")
        page.evaluate("(r)=>aqCloud._testLogin(r)", role)
        if role == "admin":
            assert page.locator("[data-expansion-entry]").count() == 0
        else:
            entry = page.locator("[data-expansion-entry] button")
            expect(entry).to_be_visible()
            entry.click()
            dialog = page.locator("#modal")
            expect(dialog).to_be_visible()
            expect(dialog.get_by_text("Fixture contract", exact=False)).to_be_visible()
            dialog.locator("details summary").click()
            pay = dialog.get_by_role("button", name="تسجيل دفعة")
            if role in ["manager", "accountant"]:
                expect(pay).to_be_visible()
                pay.click()
                dialog.locator("input[name=amount]").fill("10.001")
                dialog.get_by_role("button", name="حفظ", exact=True).click()
                page.wait_for_function("window.fixtureExpansionWrite?.action==='payment_record'")
                recorded = page.evaluate("window.fixtureExpansionWrite.data")
                assert recorded["amount"] == "10.001" and recorded["installment_id"] == 1 and recorded["request_id"]
            else:
                assert pay.count() == 0
                dialog.evaluate("el=>el.close()")
        if role in ["manager", "employee", "admin"]:
            page.evaluate("go('agentAI')")
            page.locator("[data-aq-general-ai] button").click()
            page.locator("#aq-general-input").fill("مرحبا")
            page.locator("#aq-general-send").click()
            expect(page.locator("#aq-general-status")).to_contain_text("الموافقة")
            assert page.evaluate("typeof window.fixtureAIRequest==='undefined'")
            page.locator("#aq-general-consent").check()
            page.locator("#aq-general-send").click()
            expect(page.locator("#aq-general-history")).to_contain_text("Fixture model answer")
            assert page.evaluate("window.fixtureAIRequest.consent===true && window.fixtureAIRequest.messages[0].content==='مرحبا'")
        if role=="manager":
            page.locator("#modal").evaluate("el=>{if(el.open)el.close()}")
            page.evaluate("go('home');aqSetLanguage('en')")
            page.wait_for_function("document.documentElement.lang==='en'")
            page.locator("[data-expansion-entry] button").click()
            expect(page.locator("#modal h2")).to_have_text("Projects, contracts & installments")
            expect(page.locator("#modal").get_by_text("Contract value",exact=True)).to_be_visible()
            print("PASS English expansion labels",flush=True)
        print("PASS isolated expansion browser:", role, flush=True)
        context.close()
    browser.close()
server.shutdown()
