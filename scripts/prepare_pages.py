"""Prepare only the public application assets for Cloudflare Pages."""
from pathlib import Path
import shutil
import subprocess

root = Path(__file__).resolve().parents[1]
out = root / "dist"
if out.exists():
    shutil.rmtree(out)
out.mkdir()
for name in ("index.html", "aqarak-cloud.js", "sw.js", "manifest.webmanifest", "_headers", "_redirects"):
    shutil.copy2(root / name, out / name)
shutil.copytree(root / "assets", out / "assets")
assert (out / "index.html").is_file()
assert not (out / "tests").exists()
assert not (out / "supabase").exists()
(out / "release.json").write_text(__import__("json").dumps({"commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip(), "project": "AQARAK PRO"}), encoding="utf-8")
print("PASS public-only Pages bundle", sum(p.is_file() for p in out.rglob("*")), "files")
