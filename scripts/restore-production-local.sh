#!/usr/bin/env bash
# Restore an owner's encrypted backup ONLY into a fresh local Supabase instance.
set +x
set -euo pipefail
umask 077
BASE="$(cd "$(dirname "$0")" && pwd)"
for cmd in psql python3 gpg sha256sum git; do
 command -v "$cmd" >/dev/null || { echo "Missing required local command: $cmd" >&2; exit 1; }
done
[[ -t 0 ]] || { echo 'Run interactively on the owner workstation.' >&2; exit 1; }
echo 'Start a new, disposable local Supabase instance first (supabase start in a separate directory).'
echo 'Only 127.0.0.1:54322/postgres is accepted. No port-forwarding to a remote database.'
read -r -p 'Encrypted backup.tar.gpg path: ' ARCHIVE
[[ -f "$ARCHIVE" && "$ARCHIVE" = /* ]] || { echo 'Absolute archive path required.' >&2; exit 1; }
PARENT="$(cd "$(dirname "$ARCHIVE")" && pwd -P)"
if git -C "$PARENT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then echo 'Archive must be outside Git.' >&2; exit 1; fi
read -rs -p 'Fresh local PostgreSQL connection string: ' TARGET
printf '\n'
printf '%s' "$TARGET" | python3 "$BASE/backup-url-guard.py" local
WORK="$(mktemp -d "$PARENT/restore-private-XXXXXXXX")"
trap 'unset TARGET; rm -rf -- "$WORK"' EXIT
gpg --decrypt --output "$WORK/backup.tar" "$ARCHIVE"
python3 - "$WORK" <<'PY'
from pathlib import Path
import sys, tarfile, shutil
root=Path(sys.argv[1])
expected={"roles.sql","schema.sql","data.sql","migration-history-schema.sql","migration-history-data.sql","postgres-major.txt","source-snapshot.txt","SHA256SUMS"}
with tarfile.open(root/"backup.tar","r:") as t:
    members=t.getmembers()
    if len(members)!=len(expected) or {m.name for m in members}!=expected or any(not m.isfile() for m in members):
        raise SystemExit("Unexpected archive member; no restore attempted.")
    for m in members:
        with t.extractfile(m) as src,(root/m.name).open("xb") as dst:
            shutil.copyfileobj(src,dst)
PY
# Verify only the expected local names (never execute a manifest-provided path).
( cd "$WORK"; sha256sum roles.sql schema.sql data.sql migration-history-schema.sql migration-history-data.sql postgres-major.txt source-snapshot.txt > calculated; cmp -s calculated SHA256SUMS )
query(){ psql -X -Atq --no-password -v ON_ERROR_STOP=1 --dbname="$TARGET" -c "$1" 2>"$WORK/local-error.log"; }
LOCAL="$(query "select current_database() || ':' || (current_setting('server_version_num')::int / 10000) || ':' || (to_regnamespace('aqarak_internal') is null) || ':' || (select count(*) from auth.users) || ':' || (select count(*) from storage.objects) || ':' || (select count(*) from storage.buckets) || ':' || (select count(*) from vault.secrets)")" || { echo 'Local Supabase is unavailable.' >&2; exit 1; }
MAJOR="$(cat "$WORK/postgres-major.txt")"
[[ "$MAJOR" =~ ^[0-9]+$ && "$LOCAL" == "postgres:$MAJOR:true:0:0:0:0" ]] || { echo 'Local target is not fresh, empty, and version-matched. Do not restore into existing data.' >&2; exit 1; }
read -r -p 'Type RESTORE_LOCAL to confirm the disposable local database: ' READY
[[ "$READY" == 'RESTORE_LOCAL' ]] || exit 1
# The source and target never share a connection. This single transaction must pass.
psql -X --no-password --dbname="$TARGET" --single-transaction -v ON_ERROR_STOP=1 \
 --file "$WORK/roles.sql" --file "$WORK/schema.sql" \
 --command 'SET session_replication_role = replica' --file "$WORK/data.sql" \
 >"$WORK/restore.log" 2>&1 || { echo 'Restore failed; no recovery PASS. Inspect private PostgreSQL requirements on the local workstation.' >&2; exit 1; }
# Migration history is restored only when it is absent/empty — never overwrite history.
HAS="$(query "select to_regclass('supabase_migrations.schema_migrations') is not null")"
if [[ "$HAS" == f ]]; then
 psql -X --no-password --dbname="$TARGET" --single-transaction -v ON_ERROR_STOP=1 \
  --file "$WORK/migration-history-schema.sql" --file "$WORK/migration-history-data.sql" >"$WORK/migration.log" 2>&1
elif [[ "$(query "select count(*) from supabase_migrations.schema_migrations")" == 0 ]]; then
 psql -X --no-password --dbname="$TARGET" --single-transaction -v ON_ERROR_STOP=1 \
  --file "$WORK/migration-history-data.sql" >"$WORK/migration.log" 2>&1
fi
psql -X -Atq --no-password --dbname="$TARGET" -v ON_ERROR_STOP=1 \
 -f "$BASE/backup-snapshot.sql" > "$WORK/restored-snapshot.txt" 2>"$WORK/snapshot.log"
cmp -s "$WORK/source-snapshot.txt" "$WORK/restored-snapshot.txt" || { echo 'Restored counts/content digests differ; release blocked.' >&2; exit 1; }
echo 'PASS: verified encrypted archive restored to fresh local database; selected row counts and digests match.'
echo 'Managed platform settings, role/grant equivalence and authorized Auth sign-in still need independent review.'
echo 'Keep the local restored data private; stop and securely remove the disposable instance after acceptance.'
