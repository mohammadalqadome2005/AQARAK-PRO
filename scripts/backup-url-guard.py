#!/usr/bin/env python3
"""Validate private database connection URLs without echoing credentials."""
import re
import sys
from urllib.parse import urlsplit, unquote, parse_qsl

PRODUCTION = "zfqrrrnaoqpfiaslpfby"

def valid(value: str, mode: str) -> bool:
    try:
        if not value or any(ord(c) < 32 for c in value) or any(c.isspace() for c in value):
            return False
        u = urlsplit(value)
        if u.scheme not in ("postgres", "postgresql") or u.fragment or u.path != "/postgres" or not u.password:
            return False
        opts = parse_qsl(u.query, keep_blank_values=True, strict_parsing=True)
        if len(opts) > 1 or any(k != "sslmode" for k, _ in opts):
            return False
        username = unquote(u.username or "")
        host = u.hostname or ""
        if mode == "source":
            direct = host == f"db.{PRODUCTION}.supabase.co" and username == "postgres"
            pooler = re.fullmatch(r"[a-z0-9-]+\.pooler\.supabase\.com", host) and username == f"postgres.{PRODUCTION}"
            return bool((direct or pooler) and u.port == 5432 and all(v in ("require","verify-ca","verify-full") for _,v in opts))
        if mode == "local":
            return host == "127.0.0.1" and u.port == 54322 and username == "postgres" and all(v == "disable" for _,v in opts)
        return False
    except (ValueError, TypeError):
        return False

if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) == 2 else ""
    if not valid(sys.stdin.read().rstrip("\n"), mode):
        print("Connection rejected: use the approved source or a fresh loopback Supabase instance only.", file=sys.stderr)
        sys.exit(1)
