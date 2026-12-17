\set ON_ERROR_STOP on
-- Read-only authorization metadata regression on disposable PostgreSQL.
do $$
declare bad text;
begin
 if current_database()<>'aqarak_expansion_test' then raise exception 'Fixture only';end if;
 select string_agg(c.relname,', ' order by c.relname) into bad
 from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='aqarak_internal' and c.relkind='r' and c.relname like 're_%'
 and (not c.relrowsecurity or has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
 or has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'));
 if bad is not null then raise exception 'Private expansion table boundary failed: %',bad;end if;

 select string_agg(p.proname,', ' order by p.proname) into bad
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.proname like 'aqarak_%'
 and (has_function_privilege('anon',p.oid,'EXECUTE')
 or (p.prosecdef and not coalesce('search_path=""'=any(p.proconfig),false)));
 if bad is not null then raise exception 'RPC anonymous/search_path boundary failed: %',bad;end if;

 if exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.proname in ('aqarak_workspace_write_unlocked','aqarak_push_claim','aqarak_push_finish','aqarak_scheduled_notices','aqarak_push_configure_vault','aqarak_push_vault_sender')
 and has_function_privilege('authenticated',p.oid,'EXECUTE')) then raise exception 'Server-only RPC exposed';end if;

 if not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public'
 and c.relname='aqarak_contact_events' and c.relrowsecurity
 and has_table_privilege('authenticated',c.oid,'SELECT')
 and not has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE')
 and not has_table_privilege('authenticated',c.oid,'INSERT,UPDATE,DELETE,TRUNCATE')) then
 raise exception 'Realtime event grants/RLS boundary failed';
 end if;
end $$;
\echo PASS security boundary: private RLS and ACL, protected RPC search path, anonymous and server-only restrictions.
