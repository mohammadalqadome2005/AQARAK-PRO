\set ON_ERROR_STOP on
do $$ begin if current_database()<>'aqarak_expansion_test' then raise exception 'Fixture only';end if;end $$;
\ir ../supabase/migrations/202612170007_notifications.sql
set role authenticated;
select public.fixture_identity(1,'fixture_manager','manager');
select public.aqarak_notice_send(4,null,'Fixture announcement');
select public.aqarak_workspace_write('investment_payment','{"investment_id":1,"request_id":"00000000-0000-4000-8000-000000000099","amount":1}');
select public.fixture_identity(4,'fixture_customer','customer');
do $$ begin
 if public.aqarak_notice_read(1)<>'Fixture announcement' then raise exception 'Announcement missing';end if;
 if not exists(select 1 from public.aqarak_contact_events where kind='investment_payment_confirmed') then raise exception 'Payment notification missing';end if;
 perform public.aqarak_due_reminders();perform public.aqarak_due_reminders();
end $$;
select public.fixture_identity(6,'fixture_other','customer');
do $$ begin
 begin perform public.aqarak_notice_read(1);raise exception 'Notice leaked';exception when insufficient_privilege then null;end;
 if exists(select 1 from public.aqarak_contact_events where kind='investment_payment_confirmed') then raise exception 'Payment notice leaked';end if;
end $$;
reset role;
do $$ begin
 if (select count(*) from public.aqarak_contact_events where event_key like 'due:%')<>(select count(distinct event_key) from public.aqarak_contact_events where event_key like 'due:%') then raise exception 'Duplicate reminder';end if;
end $$;
\echo PASS transactional notifications and personalized reminder isolation.
