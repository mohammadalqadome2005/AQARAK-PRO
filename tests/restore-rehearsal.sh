#!/usr/bin/env bash
# Disposable isolated database only; never a production database URL.
set -euo pipefail
export PGPASSWORD=fixture-only
host=( -h 127.0.0.1 -U postgres )
src=aqarak_expansion_test
dst=aqarak_expansion_restore
backup="$(mktemp)"
trap 'rm -f "$backup" "$backup.before" "$backup.after"' EXIT
pg_dump "${host[@]}" --format=custom --no-owner -d "$src" > "$backup"
createdb "${host[@]}" "$dst"
pg_restore "${host[@]}" --exit-on-error --no-owner -d "$dst" "$backup"
snapshot(){
 psql "${host[@]}" -d "$1" -X -Atq -v ON_ERROR_STOP=1 -f scripts/backup-snapshot.sql
}
snapshot "$src" > "$backup.before"
snapshot "$dst" > "$backup.after"
diff -u "$backup.before" "$backup.after"
echo "PASS restore rehearsal: $(wc -l < "$backup.before") fixture tables with matching counts and row-content digests"
sha256sum "$backup" | cut -d' ' -f1
