\set ON_ERROR_STOP on
do $$ begin if current_database()<>'aqarak_expansion_test' then raise exception 'Fixture only';end if;end $$;
\ir ../supabase/migrations/202612170006_ai_history.sql
set role authenticated;
select public.fixture_identity(1,'fixture_manager','manager');
select public.aqarak_ai_history_save(null,'Fixture prompt','Fixture response','general-model');
do $$ begin
 if jsonb_array_length(public.aqarak_ai_history(1)->'turns')<>1 then raise exception 'History missing';end if;
 if (public.aqarak_ai_metrics()->>'contract_commitment')::numeric<>700.005 then raise exception 'Incorrect contract total';end if;
end $$;
select public.fixture_identity(2,'fixture_employee','employee');
do $$ begin
 if jsonb_array_length(public.aqarak_ai_history(null)->'conversations')<>0 then raise exception 'History leaked';end if;
 begin perform public.aqarak_ai_history(1);raise exception 'Cross-user history';exception when insufficient_privilege then null;end;
 begin perform public.aqarak_ai_history_save(1,'Injected','Injected','general-model');raise exception 'Cross-user write';exception when insufficient_privilege then null;end;
 if (public.aqarak_ai_metrics()->>'contracts')::int<>1 then raise exception 'Employee contract scope wrong';end if;
end $$;
select public.fixture_identity(5,'fixture_admin','admin');
do $$ begin if public.aqarak_ai_metrics()?'contract_commitment' then raise exception 'Admin receives finance';end if;end $$;
select public.fixture_identity(4,'fixture_customer','customer');
do $$ begin
 begin perform public.aqarak_ai_history(null);raise exception 'Unauthorized AI history';exception when insufficient_privilege then null;end;
 begin perform public.aqarak_ai_metrics();raise exception 'Unauthorized AI metrics';exception when insufficient_privilege then null;end;
end $$;
reset role;
\echo PASS AI history ownership and restricted deterministic AQARAK metrics.
