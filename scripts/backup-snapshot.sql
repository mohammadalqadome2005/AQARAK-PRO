\set ON_ERROR_STOP on
-- Run with psql -X -At in a PRIVATE directory. Only counts and content digests
-- are emitted; no data, password hashes, email addresses or tokens are printed.
-- Compare before/after only in an approved quiet window.
begin isolation level repeatable read read only;
with tables as (
  select n.nspname,c.relname
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where c.relkind='r' and (
    n.nspname='aqarak_internal'
    or n.nspname='public' and c.relname like 'aqarak_%'
    or n.nspname='auth' and c.relname in ('users','identities')
    or n.nspname='supabase_migrations' and c.relname='schema_migrations'
    or n.nspname='storage' and c.relname in ('buckets','objects')
  )
)
select format('select %L, count(*), md5(coalesce(string_agg(md5(to_jsonb(t)::text),'''' order by md5(to_jsonb(t)::text)),'''')) from %I.%I t;',nspname||'.'||relname,nspname,relname)
from tables order by nspname,relname
\gexec
commit;
