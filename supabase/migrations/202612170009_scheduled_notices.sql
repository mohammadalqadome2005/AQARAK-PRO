-- Scheduled notifications: owner must explicitly enable the scheduler after staging acceptance.
begin;
alter table aqarak_internal.re_push_config add column scheduler_enabled boolean not null default false;
alter table aqarak_internal.re_push_config add column reminder_start_date date;
create function public.aqarak_scheduled_notices() returns integer language plpgsql security definer set search_path='' as $$
declare p jsonb;start_day date;today date:=(now() at time zone 'Asia/Amman')::date;entry record;cnt integer:=0;
begin
 select reminder_start_date into start_day from aqarak_internal.re_push_config where singleton and scheduler_enabled;
 if not found or start_day is null then return 0;end if;
 perform pg_advisory_xact_lock(hashtextextended('aqarak-scheduled-notices',0));
 select payload into strict p from aqarak_internal.demo_state where id=1;
 if (select count(distinct office) from (select x->>'office_id' office from jsonb_array_elements(p->'properties') x union select x->>'office_id' from jsonb_array_elements(p->'deals') x union select x->>'office_id' from jsonb_array_elements(p->'customers') x) t where office is not null)>1 then raise exception 'Multiple office identities unavailable';end if;
 -- Recipients are derived from existing records, not from caller-supplied role or IDs.
 for entry in
  with eligible_contracts as (
   select c.id,c.end_date,c.deal_id,d
   from aqarak_internal.re_contracts c join lateral jsonb_array_elements(p->'deals') d on (d->>'id')::bigint=c.deal_id where c.archived_at is null
  ), recipients as (
   select c.id contract_id,(a->>'id')::bigint who,c.end_date
   from eligible_contracts c cross join lateral jsonb_array_elements(p->'accounts') a
   where a->>'active'='true' and (a->>'role' in('manager','accountant') or (a->>'role'='employee' and a->'id'=c.d->'employee_id') or (a->>'role'='customer' and exists(select 1 from jsonb_array_elements(p->'customers') x where x->'id'=c.d->'customer_id' and x->>'account'=a->>'username')))
   and not exists(select 1 from aqarak_internal.re_notification_preferences pref where pref.actor_id=(a->>'id')::bigint and not pref.reminders)
  ), candidates as (
   select r.who,case when i.due_date<today then 'installment_overdue' else 'installment_due' end kind,i.id entity,'due:'||r.who||':'||i.id||':'||today key
   from recipients r join aqarak_internal.re_installments i on i.contract_id=r.contract_id where i.due_date>=start_day and i.due_date<=today+7 and i.amount>(select coalesce(sum(t.amount),0) from aqarak_internal.re_collection t where t.installment_id=i.id)
   union all
   select who,'contract_expiry',contract_id,'expiry:'||who||':'||contract_id||':'||today from recipients where end_date between today and today+30 and end_date>=start_day
   union all
   select (a->>'id')::bigint,'campaign_active',c.id,'campaign:'||c.id||':'||(a->>'id')
   from aqarak_internal.re_campaigns c cross join lateral jsonb_array_elements(p->'accounts') a
   where c.enabled and c.start_at>=start_day::timestamptz and c.start_at<=now() and c.end_at>now() and a->>'active'='true' and a->>'role' in('manager','employee','accountant','customer') and c.audience in('all',a->>'role')
   and not exists(select 1 from aqarak_internal.re_notification_preferences pref where pref.actor_id=(a->>'id')::bigint and not pref.marketing)
  )
  select * from candidates c where not exists(select 1 from public.aqarak_contact_events e where e.event_key=c.key) order by kind,entity,who limit 200
 loop
  perform aqarak_internal.contact_event(entry.who,entry.kind,entry.entity,entry.key);cnt:=cnt+1;
 end loop;
 return cnt;
end; $$;
-- Existing legacy data commit is not changed; the scheduler detects newly added public properties.
-- The start date and notification cursor prevent replay of pre-release listings.
create function aqarak_internal.notify_new_listing() returns trigger language plpgsql security definer set search_path='' as $$
declare a jsonb;x jsonb;uid bigint;start_day date;
begin
 select reminder_start_date into start_day from aqarak_internal.re_push_config where singleton and scheduler_enabled;
 if not found or start_day is null then return new;end if;
 -- No records are changed by this trigger; isolate office-wide notification use to current one-office identity schema.
 if (select count(distinct p->>'office_id') from jsonb_array_elements(new.payload->'properties') p)>1 then return new;end if;
 for x in select v from jsonb_array_elements(new.payload->'properties') v where v->>'status'='available' and not exists(select 1 from jsonb_array_elements(old.payload->'properties') previous where previous->'id'=v->'id') loop
  for a in select v from jsonb_array_elements(new.payload->'accounts') v where v->>'role'='customer' and v->>'active'='true' loop
   uid:=(a->>'id')::bigint;
   if not exists(select 1 from aqarak_internal.re_notification_preferences pref where pref.actor_id=uid and not pref.marketing) then perform aqarak_internal.contact_event(uid,'listing_new',(x->>'id')::bigint,'listing:'||(x->>'id')||':'||uid);end if;
  end loop;
 end loop;
 return new;
end; $$;
create trigger re_listing_notice after update of payload on aqarak_internal.demo_state for each row execute function aqarak_internal.notify_new_listing();
revoke execute on function public.aqarak_scheduled_notices(),aqarak_internal.notify_new_listing() from public,anon,authenticated;
grant execute on function public.aqarak_scheduled_notices() to service_role;
commit;
