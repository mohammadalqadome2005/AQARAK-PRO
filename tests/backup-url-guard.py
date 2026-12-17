#!/usr/bin/env python3
"""No passwords or production connections: exercise URL target isolation."""
import importlib.util
from pathlib import Path

path = Path(__file__).resolve().parents[1] / "scripts/backup-url-guard.py"
spec = importlib.util.spec_from_file_location("backup_guard", path)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
ref = mod.PRODUCTION
source = f"postgresql://postgres:fixture@db.{ref}.supabase.co:5432/postgres?sslmode=require"
pool = f"postgresql://postgres.{ref}:fixture@aws-0-eu-central-1.pooler.supabase.com:5432/postgres"
local = "postgresql://postgres:fixture@127.0.0.1:54322/postgres"
assert mod.valid(source, "source")
assert mod.valid(pool, "source")
assert mod.valid(local, "local")
for bad in [
    source.replace(ref, "obsmjccfwsmsrothrkcz"),
    source.replace("sslmode=require", "sslmode=disable"),
    source.replace("sslmode=require", "options=-c%20foo"),
    source.replace(":5432/", ":6543/"),
    source.replace(".supabase.co:", ".supabase.co.evil.invalid:"),
    pool.replace(f"postgres.{ref}", "postgres.other"),
    local, source.replace(":fixture@", "@"),
]:
    assert not mod.valid(bad, "source"), "unguarded source"
for bad in [
    source, pool, local.replace("127.0.0.1", "localhost"),
    local.replace("54322", "5432"), local.replace("/postgres", "/other"),
    local + "?host=db." + ref + ".supabase.co",
    local.replace("127.0.0.1", "127.0.0.1.evil.invalid"),
]:
    assert not mod.valid(bad, "local"), "unguarded target"
print("PASS local backup source and restore target isolation")
