"""Verify the precise deployed build and perform real browser sign-in.

No credentials are printed, embedded in source, or retained in artifacts.
Every currently provisioned demo account is required; the private customer
is included only when its real credentials are explicitly configured.
"""
import hashlib
import json
import subprocess
import time
import urllib.error
import urllib.request
from pathlib import Path

from live_accounts import configured_accounts
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
URL = "https://aqarak-pro.pages.dev/"
COMMIT = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
FILES = ("index.html", "aqarak-cloud.js", "sw.js", "release.json")

def deployed_matches(path):
    try:
        request = urllib.request.Request(
            URL + path + "?release=" + str(time.time_ns()),
            headers={"Cache-Control": "no-cache", "User-Agent": "Mozilla/5.0 AQARAK-release-check"},
        )
        with urllib.request.urlopen(request, timeout=12) as response:
            body = response.read()
            if path == "release.json":
                valid = json.loads(body).get("commit") == COMMIT
            else:
                valid = hashlib.sha256(body).digest() == hashlib.sha256((ROOT / path).read_bytes()).digest()
            return valid, f"HTTP {response.status}, bytes={len(body)}"
    except urllib.error.HTTPError as error:
        return False, f"HTTP {error.code}"
    except Exception as error:
        return False, type(error).__name__

def verify_release():
    pending = set(FILES)
    for attempt in range(24):
        for path in sorted(pending):
            ok, detail = deployed_matches(path)
            if ok:
                pending.remove(path)
                print("PASS deployed " + path + " " + detail, flush=True)
            elif attempt in (0, 5, 11, 23):
                print("DIAG " + path + " " + detail, flush=True)
        if not pending:
            break
        time.sleep(5)
    assert not pending, "Deployed assets or commit marker differ: " + ", ".join(sorted(pending))
    print("PASS published files and source commit match", flush=True)

def verify_accounts(accounts):
    failures = []
    with sync_playwright() as p:
        browser = p.chromium.launch()
        for account in accounts:
            username, role = account["username"], account["role"]
            context = browser.new_context(viewport={"width": 390, "height": 844}, service_workers="block")
            try:
                page = context.new_page()
                errors = []
                page.on("pageerror", lambda e: errors.append(type(e).__name__))
                response = page.goto(URL + "?release=" + str(time.time_ns()), wait_until="domcontentloaded")
                assert response and response.ok
                identifier = account["email"] if username == "mqd05" else username
                page.locator("#login-user").fill(identifier)
                page.locator("#login-pass").fill(account["password"])
                page.locator(".sign-in").click()
                page.wait_for_function(
                    "(a)=>db._scope===a.role&&current()?.username===a.username&&document.querySelector(a.role==='customer'?'.v3-store-filters':'.v3-dashboard[data-role='+a.role+']')!==null",
                    arg={"role": role, "username": username}, timeout=45000,
                )
                assert page.evaluate("db.accounts.every(a=>!('password' in a))")
                if role == "employee":
                    assert page.evaluate("db.accounts.length===1&&db.deals.length>0&&db.deals.every(d=>d.employee_id===current().id)")
                if role == "admin":
                    assert page.evaluate("Array.isArray(db._integrity)&&db._integrity.length===0")
                    assert page.evaluate("db.audit.filter(a=>a.archived_actor_name).length>=4")
                    page.evaluate("go('audit')")
                    page.locator("#main tbody tr").first.wait_for()
                    assert page.locator("#main tbody").evaluate("(e)=>db.audit.filter(a=>a.archived_actor_name).every(a=>e.textContent.includes(a.archived_actor_name))")
                assert page.evaluate("document.documentElement.scrollWidth<=window.innerWidth+2")
                assert not errors, "Unexpected browser exception"
                page.evaluate("()=>logout()")
                page.locator("#login-user").wait_for(timeout=20000)
                print(f"PASS live browser {username} ({role})", flush=True)
            except Exception as error:
                failures.append(username)
                print(f"FAIL live browser {username}: {type(error).__name__}", flush=True)
            finally:
                context.close()
        browser.close()
    assert not failures, f"{len(failures)} configured account browser checks failed"
    print(f"PASS {len(accounts)}/{len(accounts)} configured accounts on live website", flush=True)

if __name__ == "__main__":
    verify_release()
    verify_accounts(configured_accounts())
