#!/usr/bin/env bash
# Owner workstation only. No production writes; no credentials or dumps in GitHub.
set -euo pipefail
umask 077
for cmd in supabase gpg tar sha256sum; do
  command -v "$cmd" >/dev/null || { echo "Missing required local command: $cmd" >&2; exit 1; }
done
[[ -t 0 ]] || { echo 'Run interactively on the owner workstation.' >&2; exit 1; }
echo 'AQARAK production backup only; no migration or restore.'
echo 'Use the official CLI account authentication first: supabase login'
echo 'No database password change is performed. The CLI may still require it.'
echo 'If the CLI cannot obtain access, stop; do not reset a password.'
read -r -p 'Type BACKUP after signing into the official CLI: ' READY
[[ "$READY" == 'BACKUP' ]] || exit 1
# Require an explicitly chosen local destination outside the source checkout.
printf 'Enter an absolute path to a private local backup directory: '
IFS= read -r DEST
[[ "$DEST" = /* && -d "$DEST" ]] || { echo 'Existing absolute directory required.' >&2; exit 1; }
if git -C "$DEST" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
 echo 'Backup directory must not be inside any Git working tree.' >&2; exit 1
fi
OUT="$(mktemp -d "$DEST/aqarak-private-XXXXXXXX")"
chmod 700 "$OUT"
echo "Private working directory: $OUT"
# Recent CLI supports explicit --remote=project-ref; never guess a linked target.
if ! supabase db dump --help | grep -q -- "--remote"; then
 echo "Update to the current official Supabase CLI; no backup attempted." >&2; exit 1
fi
unset SUPABASE_DB_PASSWORD
cd "$OUT"
# Supabase CLI uses a local container; run during an approved quiet backup window.
# Each command must succeed; this is a logical backup, not a single atomic PITR snapshot.
supabase db dump --remote=zfqrrrnaoqpfiaslpfby -f "$OUT/roles.sql" --role-only
supabase db dump --remote=zfqrrrnaoqpfiaslpfby -f "$OUT/schema.sql"
supabase db dump --remote=zfqrrrnaoqpfiaslpfby -f "$OUT/data.sql" --use-copy --data-only -x storage.buckets_vectors -x storage.vector_indexes
supabase db dump --remote=zfqrrrnaoqpfiaslpfby -f "$OUT/migration-history-schema.sql" --schema supabase_migrations
supabase db dump --remote=zfqrrrnaoqpfiaslpfby -f "$OUT/migration-history-data.sql" --schema supabase_migrations --use-copy --data-only
for name in roles.sql schema.sql data.sql migration-history-schema.sql migration-history-data.sql; do
 [[ -s "$OUT/$name" ]] || { echo "Missing backup component: $name" >&2; exit 1; }
done
( cd "$OUT"; sha256sum ./*.sql > SHA256SUMS; tar -cf backup.tar ./*.sql SHA256SUMS )
echo 'Choose a strong archive passphrase in the GPG prompt, and keep it offline.'
gpg --symmetric --cipher-algo AES256 --output "$OUT/backup.tar.gpg" "$OUT/backup.tar"
[[ -s "$OUT/backup.tar.gpg" ]]
# Re-read the encrypted archive, then verify each decrypted component.
# No output of SQL content into the terminal.
mkdir -m 700 "$OUT/verification"
gpg --decrypt "$OUT/backup.tar.gpg" | tar -xf - -C "$OUT/verification"
( cd "$OUT/verification"; sha256sum -c SHA256SUMS )
( cd "$OUT"; sha256sum backup.tar.gpg > backup.tar.gpg.sha256 )
echo "Encrypted archive verified: $OUT/backup.tar.gpg"
echo 'This is an archive integrity test, NOT yet proof of database restoration.'
echo 'SQL plaintext stays in the private directory until you safely validate and remove it.'
echo 'Do not upload to GitHub or chat. Keep an offline copy. Restore only to an authorized isolated project.'
