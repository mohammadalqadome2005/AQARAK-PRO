"""Build an isolated AQARAK preview without deploying or reading credentials."""
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STAGE = "https://obsmjccfwsmsrothrkcz.supabase.co"
PUB = "sb_publishable_tZ5d5Xrlb7eUCrxAyKX3ag_DH2TnmG4"  # public client key
PROD_REF = "zfqrrrnaoqpfiaslpfby"

def fail(message):
    raise SystemExit(message)

subprocess.run([sys.executable, str(ROOT / "scripts/prepare_pages.py")], check=True)
dist = ROOT / "dist"
js = dist / "aqarak-cloud.js"
source = js.read_text(encoding="utf-8")
pattern = r'const base="https://' + PROD_REF + r'\.supabase\.co", key="([^"]+)";'
matches = list(re.finditer(pattern, source))
if len(matches) != 1:
    fail("Refusing staging bundle: expected exactly one official cloud configuration")
production_key = matches[0][1]
source = re.sub(pattern, f'const base="{STAGE}", key="{PUB}";', source, count=1)
js.write_text(source, encoding="utf-8")
headers = dist / "_headers"
headers.write_text(headers.read_text(encoding="utf-8").replace(PROD_REF + ".supabase.co", STAGE.split("//")[1]) +
    "\n/*\n  X-Robots-Tag: noindex, nofollow\n", encoding="utf-8")
(dist / "robots.txt").write_text("User-agent: *\nDisallow: /\n", encoding="utf-8")
release = dist / "release.json"
marker = json.loads(release.read_text(encoding="utf-8"))
marker.update(environment="staging", supabase_project=STAGE.split("//")[1].split(".")[0])
release.write_text(json.dumps(marker, sort_keys=True) + "\n", encoding="utf-8")

# Check all copied files including nested assets and worker scripts. No text or
# binary artifact may embed the official project reference or production key.
for path in dist.rglob("*"):
    if path.is_file():
        data = path.read_bytes()
        if PROD_REF.encode() in data or production_key.encode() in data:
            fail("Refusing staging bundle: official cloud configuration in " + str(path.relative_to(dist)))
if source.count(STAGE) != 1 or source.count(PUB) != 1:
    fail("Refusing staging bundle: invalid staging configuration")
print("PASS staging-only cloud configuration, deployment marker and noindex")
