"""Run locally from a trusted checkout. Never put passwords into source files."""
import getpass
import json
import re
import shutil
import subprocess
import urllib.request
import urllib.error
from pathlib import Path

REPO = "mohammadalqadome2005/AQARAK-PRO"
ROLES = ("manager", "employee", "accountant", "admin", "customer")

def main():
    if not shutil.which("gh"):
        raise SystemExit("Install GitHub CLI from https://cli.github.com/ and run gh auth login.")
    if subprocess.run(["gh", "auth", "status"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode:
        raise SystemExit("Run gh auth login first.")
    js = (Path(__file__).resolve().parents[1] / "aqarak-cloud.js").read_text(encoding="utf-8")
    base, key = re.search(r'const base="([^"]+)", key="([^"]+)"', js).groups()
    def call(path, body=None, token=None):
        headers = {"apikey": key, "Content-Type": "application/json"}
        if token:
            headers["Authorization"] = "Bearer " + token
        request = urllib.request.Request(base + path, headers=headers, data=None if body is None else json.dumps(body).encode())
        with urllib.request.urlopen(request, timeout=25) as response:
            return json.loads(response.read() or b"null")
    accounts = {}
    for role in ROLES:
        print("\nRole:", role)
        username = input("Username [" + role + "]: ").strip() or role
        email = input("Email [aqarak-" + username + "@example.com]: ").strip() or "aqarak-" + username + "@example.com"
        password = getpass.getpass("Password (hidden): ")
        if not password:
            raise SystemExit("Empty password; no secret saved.")
        session = None
        try:
            session = call("/auth/v1/token?grant_type=password", {"email": email, "password": password})
            token = session["access_token"]
            user = call("/auth/v1/user", token=token)
            meta = user["app_metadata"]
            if meta.get("aqarak_demo") is not True or meta.get("aqarak_role") != role or meta.get("aqarak_username") != username:
                raise ValueError("Account role or username mismatch")
            result = call("/rest/v1/rpc/aqarak_demo_read", {"p_revision": -1}, token)
            if result["payload"]["_scope"] != role:
                raise ValueError("Unexpected data scope")
        except (urllib.error.URLError, ValueError, KeyError, TypeError):
            raise SystemExit("Authentication/scope verification failed for " + role + ". No secret saved.") from None
        finally:
            if session and session.get("access_token"):
                try:
                    call("/auth/v1/logout?scope=local", {}, session["access_token"])
                except (urllib.error.URLError, ValueError):
                    pass
        accounts[role] = {"username": username, "email": email, "password": password}
        print("PASS", role, "authentication and data scope")
    print("\nAll five accounts verified. The next step stores them as an encrypted GitHub Actions secret.")
    if input("Type SAVE to update the secret: ") != "SAVE":
        raise SystemExit("Cancelled. No secret saved.")
    result = subprocess.run(["gh", "secret", "set", "AQARAK_TEST_ACCOUNTS", "--repo", REPO], input=json.dumps(accounts), text=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if result.returncode:
        raise SystemExit("GitHub refused secret update; verify repository permissions.")
    print("Secret configured. Re-run failed cloud-auth and published-browser jobs from GitHub Actions.")

if __name__ == "__main__":
    main()
