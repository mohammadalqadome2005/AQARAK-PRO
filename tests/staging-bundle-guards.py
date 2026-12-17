"""Unit-test release isolation without network, credentials or real data."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from verify_staging_bundle import verify

PROD_REF = "zfqrrrnaoqpfiaslpfby"
COMMIT = "a" * 40
PROD_KEY = "fixture-production-marker"

class StagingGuards(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / "scripts").mkdir()
        shutil.copy2(ROOT / "scripts/prepare_staging.py", self.root / "scripts/prepare_staging.py")
        # Minimal stand-in for the normal packaging script; production key is fictitious.
        (self.root / "scripts/prepare_pages.py").write_text("""
from pathlib import Path
import json
root = Path(__file__).resolve().parents[1]
dist = root / "dist"
dist.mkdir()
(dist / "assets").mkdir()
for name in ("index.html", "sw.js", "manifest.webmanifest", "_headers", "_redirects"):
    (dist / name).write_text("fixture")
(dist / "aqarak-cloud.js").write_text('const base="https://'+ "zfqrrrnaoqpfiaslpfby" +'.supabase.co", key="fixture-production-marker";')
(dist / "release.json").write_text(json.dumps({"commit":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","project":"AQARAK PRO"}))
if (root / "contamination").exists():
    (dist / "assets" / "bad.js").write_bytes((root / "contamination").read_bytes())
""", encoding="utf-8")

    def build(self):
        return subprocess.run([sys.executable, str(self.root / "scripts/prepare_staging.py")],
                              text=True, capture_output=True)

    def test_clean_package_passes(self):
        result = self.build()
        self.assertEqual(result.returncode, 0, result.stderr)
        verify(self.root / "dist", COMMIT)
        with self.assertRaises(ValueError):
            verify(self.root / "dist", "b" * 40)

    def test_nested_production_origin_rejected(self):
        (self.root / "contamination").write_text(PROD_REF)
        self.assertNotEqual(self.build().returncode, 0)

    def test_nested_production_key_rejected(self):
        (self.root / "contamination").write_text(PROD_KEY)
        self.assertNotEqual(self.build().returncode, 0)

if __name__ == "__main__":
    unittest.main()
