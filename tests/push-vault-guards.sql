\set ON_ERROR_STOP on
\ir ../supabase/migrations/202612170012_push_vault_dispatch.sql
-- The migration must be disabled by default and its server endpoints inaccessible to normal users.
do $$
begin
 if exists(select 1 from aqarak_internal.re_push_config where enabled or vault_private is not null or vault_dispatch is not null) then raise exception 'unexpected automatic push activation';end if;
 if has_function_privilege('authenticated','public.aqarak_push_vault_sender(text)','execute') or has_function_privilege('anon','public.aqarak_push_vault_sender(text)','execute') or has_function_privilege('authenticated','public.aqarak_push_configure_vault(text,text,text,text,text,timestamptz)','execute') or has_function_privilege('anon','aqarak_internal.push_vault_tick()','execute') then raise exception 'unauthorized Vault privilege';end if;
end $$;
\echo PASS private Vault dispatch configuration, no default activation or client access.
