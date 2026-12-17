\set ON_ERROR_STOP on
do $$ begin if current_database()<>'aqarak_expansion_test' then raise exception 'Fixture only';end if;end $$;
create role service_role nologin;
\ir ../supabase/migrations/202612170008_web_push.sql
set role authenticated;
select public.fixture_identity(4,'fixture_customer','customer');
do $$ begin
 if (public.aqarak_push_config()->>'enabled')::boolean then raise exception 'Push enabled without opt-in';end if;
 if has_function_privilege('authenticated','public.aqarak_push_claim()','EXECUTE') then raise exception 'Queue leaked';end if;
end $$;
reset role;
update aqarak_internal.re_push_config set enabled=true,vapid_public_key=repeat('a',87);
set role authenticated;
select public.fixture_identity(4,'fixture_customer','customer');
select public.aqarak_push_subscription(jsonb_build_object('endpoint','https://fcm.googleapis.com/fcm/send/fixture','keys',jsonb_build_object('p256dh',repeat('a',87),'auth',repeat('b',22))),true);
select public.fixture_identity(6,'fixture_other','customer');
do $$ begin
 begin perform public.aqarak_push_subscription(jsonb_build_object('endpoint','https://fcm.googleapis.com/fcm/send/fixture','keys',jsonb_build_object('p256dh',repeat('a',87),'auth',repeat('b',22))),true);raise exception 'Subscription hijacked';exception when insufficient_privilege then null;end;
end $$;
select public.fixture_identity(1,'fixture_manager','manager');
select public.aqarak_notice_send(4,null,'New fixture push notification');
reset role;
set role service_role;
do $$ declare q jsonb; begin
 q:=public.aqarak_push_claim();
 if jsonb_array_length(q)<>1 then raise exception 'Wrong queue: %',q;end if;
 if jsonb_array_length(public.aqarak_push_claim())<>0 then raise exception 'Duplicate push delivery';end if;
 perform public.aqarak_push_finish((q->0->>'subscription_id')::bigint,(q->0->>'event_id')::bigint,'sent');
end $$;
reset role;
update aqarak_internal.re_push_config set enabled=false;
\echo PASS scoped web push queue, disabled by default, endpoint ownership, duplicate prevention (no external delivery).
