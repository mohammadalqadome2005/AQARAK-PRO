\set ON_ERROR_STOP on
do $$ begin if current_database()<>'aqarak_expansion_test' then raise exception 'Fixture only';end if;end $$;
\ir ../supabase/migrations/202612170011_ai_history_management.sql
set role authenticated;
select public.fixture_identity(1,'fixture_manager','manager');
select public.aqarak_ai_history_save(null,'Unique private Aqarak QA question','Private answer text','general-model');
do $$ declare c bigint; begin
 select (x->>'id')::bigint into c from jsonb_array_elements(public.aqarak_ai_history_search('private answer')->'conversations') x;
 if c is null then raise exception 'Private content search missing';end if;
 perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',false);
 perform set_config('request.jwt.claims','{"app_metadata":{"aqarak_demo":true,"aqarak_username":"fixture_employee","aqarak_role":"employee"}}',false);
 if jsonb_array_length(public.aqarak_ai_history_search('private answer')->'conversations')<>0 then raise exception 'Cross-account search leaked';end if;
 begin perform public.aqarak_ai_history_delete(c);raise exception 'Cross-account deletion permitted';exception when insufficient_privilege then null;end;
 perform public.fixture_identity(1,'fixture_manager','manager');
 if public.aqarak_ai_history_delete(c)<>true then raise exception 'Delete failed';end if;
 if jsonb_array_length(public.aqarak_ai_history_search('private answer')->'conversations')<>0 then raise exception 'Deleted history remained';end if;
 begin perform public.aqarak_ai_history(c);raise exception 'Deleted history accessible';exception when insufficient_privilege then null;end;
end $$;
reset role;
\echo PASS private AI search, ownership-scoped deletion, and inaccessible deleted history
