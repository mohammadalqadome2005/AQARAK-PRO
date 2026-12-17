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
 psql "${host[@]}" -d "$1" -At -v ON_ERROR_STOP=1 <<'SQL'
 with tables as (select n.nspname,c.relname from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname in('aqarak_internal','public','auth'))
 select format('select %L, count(*), md5(coalesce(string_agg(md5(to_jsonb(t)::text),'''' order by md5(to_jsonb(t)::text)),'''')) from %I.%I t;',nspname||'.'||relname,nspname,relname) from tables order by nspname,relname
 \gexec
SQL
}
snapshot "$src" > "$backup.before"
snapshot "$dst" > "$backup.after"
diff -u "$backup.before" "$backup.after"
echo "PASS restore rehearsal: $(wc -l < "$backup.before") fixture tables with matching counts and row-content digests"
sha256sum "$backup" | cut -d' ' -f1
