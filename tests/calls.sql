\set ON_ERROR_STOP on
do $$ begin if current_database()<>'aqarak_expansion_test' then raise exception 'Fixture only';end if;end $$;
\ir ../supabase/migrations/202612170005_calls.sql
set role authenticated;
select public.fixture_identity(4,'fixture_customer','customer');
select public.aqarak_call_write('start','{"thread_id":1,"mode":"video","offer":"v=0 fixture offer"}');
do $$ begin
 begin perform public.aqarak_call_write('accept','{"id":1,"answer":"v=0 fixture answer"}');raise exception 'Caller self accepted';exception when insufficient_privilege then null;end;
end $$;
select public.fixture_identity(6,'fixture_other','customer');
do $$ begin
 if jsonb_array_length(public.aqarak_call_read())<>0 then raise exception 'Call metadata leaked';end if;
 begin perform public.aqarak_call_write('end','{"id":1}');raise exception 'Third party terminated call';exception when insufficient_privilege then null;end;
end $$;
select public.fixture_identity(2,'fixture_employee','employee');
select public.aqarak_call_write('accept','{"id":1,"answer":"v=0 fixture answer"}');
select public.fixture_identity(4,'fixture_customer','customer');
do $$ begin if public.aqarak_call_read()->0->>'state'<>'accepted' then raise exception 'Call response missing';end if;end $$;
select public.aqarak_call_write('end','{"id":1}');
do $$ begin if public.aqarak_call_read()->0->>'offer' is not null or public.aqarak_call_read()->0->>'answer' is not null then raise exception 'SDP not purged';end if;end $$;
reset role;
\echo PASS WebRTC signaling participant isolation and state transitions.
