#!/usr/bin/env bash
# Owner's trusted workstation only. Never upload SQL, credentials, or archive.
set +x
set -euo pipefail
umask 077
BASE="$(cd "$(dirname "$0")" && pwd)"
for cmd in supabase psql python3 gpg tar sha256sum git; do
  command -v "$cmd" >/dev/null || { echo "Missing required local command: $cmd" >&2; exit 1; }
done
[[ -t 0 ]] || { echo 'Run interactively on the owner workstation.' >&2; exit 1; }
echo 'Read-only logical backup of AQARAK production. No password reset or account linking.'
echo 'Run during an approved quiet window; the existing source connection is entered privately below.'
read -r -p 'Type BACKUP to proceed: ' READY
[[ "$READY" == 'BACKUP' ]] || exit 1
read -r -p 'Existing private local backup directory (absolute path, outside Git): ' DEST
[[ "$DEST" = /* && -d "$DEST" ]] || { echo 'Existing absolute directory required.' >&2; exit 1; }
if git -C "$DEST" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo 'Backup directory must not be inside a Git working tree.' >&2; exit 1
fi
read -rs -p 'Official Supabase Session pooler/direct PostgreSQL connection string: ' SOURCE
printf '\n'
printf '%s' "$SOURCE" | python3 "$BASE/backup-url-guard.py" source
[[ "$SOURCE" == *\?* ]] || SOURCE="$SOURCE?sslmode=require"
HELP="$(supabase db dump --help)"
if grep -q -- '--remote' <<<"$HELP"; then FLAG=--remote
elif grep -q -- '--db-url' <<<"$HELP"; then FLAG=--db-url
else echo 'No supported explicit connection flag in this CLI; stop.' >&2; exit 1; fi
OUT="$(mktemp -d "$DEST/aqarak-private-XXXXXXXX")"
WORK="$(mktemp -d "$OUT/work-XXXXXXXX")"
trap 'unset SOURCE; rm -rf -- "$WORK"' EXIT
cd "$WORK"
# Suppress diagnostic strings that could include a connection URL; no raw SQL is printed.
source_query(){ psql -X -Atq --no-password -v ON_ERROR_STOP=1 --dbname="$SOURCE" -c "$1" 2>"$WORK/source-error.log"; }
snapshot(){ psql -X -Atq --no-password -v ON_ERROR_STOP=1 --dbname="$SOURCE" -f "$BASE/backup-snapshot.sql" 2>"$WORK/snapshot-error.log"; }
# The documented recovery flow below intentionally does not handle external Storage
# objects or encrypted Vault material. Fail closed instead of calling a partial dump complete.
CHECK="$(source_query "select (select count(*) from storage.objects) || ':' || (select count(*) from vault.secrets) || ':' || (select count(*) from storage.buckets)")" || { echo 'Source access/preflight failed. Do not change the password or paste it into chat.' >&2; exit 1; }
[[ "$CHECK" == '0:0:0' ]] || { echo 'Storage or Vault is nonempty; separate owner-authorized recovery is required.' >&2; exit 1; }
source_query "select current_setting('server_version_num')::int / 10000" > "$WORK/postgres-major.txt"
snapshot > "$WORK/source-snapshot.txt"
[[ -s "$WORK/source-snapshot.txt" ]]
dump(){ supabase db dump "$FLAG=$SOURCE" "$@" >"$WORK/dump.log" 2>&1 || { echo 'Supabase dump failed; no verified backup was created.' >&2; return 1; }; }
dump -f "$WORK/roles.sql" --role-only
dump -f "$WORK/schema.sql"
dump -f "$WORK/data.sql" --use-copy --data-only -x storage.buckets_vectors -x storage.vector_indexes
dump -f "$WORK/migration-history-schema.sql" --schema supabase_migrations
dump -f "$WORK/migration-history-data.sql" --schema supabase_migrations --use-copy --data-only
snapshot > "$WORK/source-after.txt"
[[ "$(source_query "select (select count(*) from storage.objects) || ':' || (select count(*) from vault.secrets) || ':' || (select count(*) from storage.buckets)")" == '0:0:0' ]]
cmp -s "$WORK/source-snapshot.txt" "$WORK/source-after.txt" || { echo 'Source changed during backup; repeat in a quiet window.' >&2; exit 1; }
unset SOURCE
files=(roles.sql schema.sql data.sql migration-history-schema.sql migration-history-data.sql postgres-major.txt source-snapshot.txt)
for name in "${files[@]}"; do [[ -s "$WORK/$name" ]] || { echo "Missing backup component: $name" >&2; exit 1; }; done
( cd "$WORK"; sha256sum "${files[@]}" > SHA256SUMS; tar -cf backup.tar "${files[@]}" SHA256SUMS )
echo 'Choose a strong GPG archive passphrase and retain it privately/offline.'
gpg --symmetric --cipher-algo AES256 --output "$WORK/backup.tar.gpg" "$WORK/backup.tar"
gpg --decrypt --output "$WORK/decrypted-check.tar" "$WORK/backup.tar.gpg"
cmp -s "$WORK/backup.tar" "$WORK/decrypted-check.tar" || { echo 'Encrypted archive verification failed.' >&2; exit 1; }
mv "$WORK/backup.tar.gpg" "$OUT/backup.tar.gpg"
( cd "$OUT"; sha256sum backup.tar.gpg > backup.tar.gpg.sha256 )
echo "Encrypted and verified archive: $OUT/backup.tar.gpg"
echo 'Archive integrity passed; actual local restore still required.'
echo 'Keep the archive offline. Never send credentials, dumps, or digests in chat or GitHub.'
