"""Validate that a prepared bundle cannot accidentally use AQARAK production."""
import argparse
import json
import re
from pathlib import Path

PROD_REF = "zfqrrrnaoqpfiaslpfby"
STAGE_REF = "obsmjccfwsmsrothrkcz"
STAGE_URL = "https://" + STAGE_REF + ".supabase.co"
STAGE_KEY = "sb_publishable_tZ5d5Xrlb7eUCrxAyKX3ag_DH2TnmG4"

def verify(dist: Path, commit: str):
    expected = {"index.html", "aqarak-cloud.js", "sw.js", "manifest.webmanifest", "_headers", "_redirects",
                "release.json", "robots.txt", "assets"}
    if {p.name for p in dist.iterdir()} != expected:
        raise ValueError("unexpected staging bundle contents")
    marker = json.loads((dist / "release.json").read_text(encoding="utf-8"))
    if (not re.fullmatch(r"[0-9a-f]{40}", commit) or marker.get("commit") != commit or
            marker.get("environment") != "staging" or marker.get("supabase_project") != STAGE_REF):
        raise ValueError("staging release identity mismatch")
    cloud = (dist / "aqarak-cloud.js").read_text(encoding="utf-8")
    if f'const base="{STAGE_URL}", key="{STAGE_KEY}";' not in cloud:
        raise ValueError("missing staging cloud configuration")
    if "X-Robots-Tag: noindex, nofollow" not in (dist / "_headers").read_text() or "Disallow: /" not in (dist / "robots.txt").read_text():
        raise ValueError("missing crawler protections")
    paths = [p for p in dist.rglob("*") if p.is_file()]
    for p in paths:
        if PROD_REF.encode() in p.read_bytes():
            raise ValueError("production reference in " + str(p.relative_to(dist)))
    print("PASS checked", len(paths), "staging files and exact commit", commit)

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("dist", type=Path)
    parser.add_argument("--commit", required=True)
    args = parser.parse_args()
    verify(args.dist, args.commit)
