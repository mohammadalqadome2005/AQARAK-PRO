\set ON_ERROR_STOP on
do $$ begin if current_database()<>'aqarak_expansion_test' then raise exception 'Fixture only';end if;end $$;
\ir ../supabase/migrations/202612170009_scheduled_notices.sql
set role service_role;
do $$ begin if public.aqarak_scheduled_notices()<>0 then raise exception 'Scheduler enabled prematurely';end if;end $$;
reset role;
update aqarak_internal.re_push_config set scheduler_enabled=true,reminder_start_date='2026-12-01';
set role service_role;
select public.aqarak_scheduled_notices();
do $$ begin if public.aqarak_scheduled_notices()<>0 then raise exception 'Schedule duplicate';end if;end $$;
reset role;
-- No production-like legacy update: check trigger remains inert while disabled.
update aqarak_internal.re_push_config set scheduler_enabled=false;
do $$ begin
 if has_function_privilege('authenticated','public.aqarak_scheduled_notices()','EXECUTE') then raise exception 'Scheduler exposed';end if;
 if not exists(select 1 from public.aqarak_contact_events where kind='campaign_active' and recipient=6) then raise exception 'Scheduled campaign missing';end if;
 if exists(select 1 from public.aqarak_contact_events where kind='campaign_active' and recipient=4) then raise exception 'Marketing opt-out bypassed';end if;
end $$;
\echo PASS authorized scheduled reminders, scheduled campaigns, no historical replay without owner config.
