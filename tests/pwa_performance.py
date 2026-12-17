"""Read-only local PWA and first-render budgets; no credentials or external writes."""
import os, threading, json, time
from pathlib import Path
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parents[1]
os.chdir(root)
server=ThreadingHTTPServer(("127.0.0.1",0),SimpleHTTPRequestHandler)
threading.Thread(target=server.serve_forever,daemon=True).start()
url=f"http://127.0.0.1:{server.server_port}/"
files=["index.html","assets/premium-v3.css","assets/premium-v3.js","assets/v7-experience.css","assets/v7-experience.js","assets/brand/reference.css","aqarak-cloud.js","assets/property-photos.js","assets/english-catalog.js"]
core=sum((root/name).stat().st_size for name in files)
# Retain the original core ceiling plus a 1 KiB integration bridge; separately bound the additive feature code.
expansion=sum((root/name).stat().st_size for name in ["assets/expansion-phase1.js","assets/general-ai.js"])
assert core<484*1024,("core code budget including bounded integration and Realtime bridges",core)
assert expansion<24*1024,("expansion code budget",expansion)
workspace=sum((root/name).stat().st_size for name in ["assets/workspace-entry.js","assets/workspace-ops.js","assets/contact.js","assets/calls.js"])
assert workspace<48*1024,("workspace code budget",workspace)
total=core+expansion+workspace
print(f"PERF app code uncompressed {total} bytes (core {core}, expansion {expansion})",flush=True)
with sync_playwright() as p:
 browser=p.chromium.launch()
 for width,height in [(1440,900),(390,844)]:
  context=browser.new_context(viewport={"width":width,"height":height},service_workers="allow",color_scheme="light")
  page=context.new_page()
  errors=[]
  page.on("pageerror",lambda e:errors.append(str(e)))
  # Public shell only; no account session and no real API writes.
  page.route("https://**/*",lambda route:route.abort())
  start=time.perf_counter()
  page.goto(url,wait_until="domcontentloaded")
  page.locator("#login").wait_for()
  ms=round((time.perf_counter()-start)*1000)
  assert ms<5000,("public shell budget",width,ms)
  print(f"PERF public shell {width}x{height}: {ms}ms",flush=True)
  page.wait_for_function("navigator.serviceWorker.controller!==null",timeout=30000)
  cached=page.evaluate("""async()=>{const keys=await caches.keys();const k=keys.find(x=>x.startsWith('aqarak-pro-pages-v60:'));if(!k)return false;const c=await caches.open(k);return Boolean(await c.match('./assets/v7-experience.css')&&await c.match('./assets/v7-experience.js')&&await c.match('./index.html')&&await c.match('./assets/brand/login-scene.webp')&&await c.match('./assets/brand/logo-full.webp')&&await c.match('./assets/brand/reference.css?v=52')&&await c.match('./assets/logo-mark.svg')&&await c.match('./assets/expansion-phase1.js')&&await c.match('./assets/general-ai.js')&&await c.match('./assets/workspace-entry.js')&&await c.match('./assets/workspace-ops.js')&&await c.match('./assets/contact.js')&&await c.match('./assets/calls.js'))}""")
  assert cached,"V7 core assets not cached"
  assert page.evaluate("db.accounts.length===0 && db.customers.length===0 && db.deals.length===0 && db.payments.length===0")
  context.set_offline(True)
  page.reload(wait_until="domcontentloaded")
  page.locator("#login").wait_for(timeout=15000)
  assert page.evaluate("document.documentElement.classList.contains('aq-dark') && getComputedStyle(document.documentElement).colorScheme==='dark'")
  assert page.locator("#aq-theme,.aq-theme-mode,.aq-theme-label").count()==0
  assert page.locator(".v7-install").count()==1
  assert page.evaluate("document.documentElement.scrollWidth<=window.innerWidth+2")
  assert not errors,errors
  print(f"PASS PWA offline shell and V7 cache {width}x{height}",flush=True)
  context.close()
 browser.close()
server.shutdown()
