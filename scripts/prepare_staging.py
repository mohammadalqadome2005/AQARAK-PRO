"""Build an explicitly isolated AQARAK preview. No deployment or credentials."""
import subprocess, sys, re
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
STAGE="https://obsmjccfwsmsrothrkcz.supabase.co"
PUB="sb_publishable_tZ5d5Xrlb7eUCrxAyKX3ag_DH2TnmG4" # public client key
PROD="zfqrrrnaoqpfiaslpfby.supabase.co"
subprocess.run([sys.executable,str(ROOT/"scripts/prepare_pages.py")],check=True)
dist=ROOT/"dist"
js=dist/"aqarak-cloud.js"
source,n=re.subn(r'const base="https://[^"]+", key="[^"]+";',
    'const base="'+STAGE+'", key="'+PUB+'";',js.read_text(),count=1)
assert n==1 and PROD not in source
js.write_text(source)
headers=dist/"_headers"
headers.write_text(headers.read_text().replace(PROD,STAGE.split("//")[1])+
    "\n/*\n  X-Robots-Tag: noindex, nofollow\n")
(dist/"robots.txt").write_text("User-agent: *\nDisallow: /\n")
print("PASS staging-only Supabase endpoint and noindex")
