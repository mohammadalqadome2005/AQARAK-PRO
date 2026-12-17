-- Transactional in-app notifications, scoped and idempotent due reminders.
begin;
create function aqarak_internal.notify_deal(deal bigint,k text,entity bigint,event_key text default null) returns void
language plpgsql security definer set search_path='' as $$
declare p jsonb;d jsonb;cust bigint;emp bigint;
begin
 select payload into strict p from aqarak_internal.demo_state where id=1;
 select x into d from jsonb_array_elements(p->'deals') x where (x->>'id')::bigint=deal;
 if d is null then return;end if;
 select (a->>'id')::bigint into cust from jsonb_array_elements(p->'customers') x join lateral jsonb_array_elements(p->'accounts') a on a->>'username'=x->>'account' where x->'id'=d->'customer_id' and a->>'role'='customer' and a->>'active'='true';
 emp:=(d->>'employee_id')::bigint;
 if cust is not null then perform aqarak_internal.contact_event(cust,k,entity,case when event_key is not null then event_key||':'||cust::text end);end if;
 if exists(select 1 from jsonb_array_elements(p->'accounts') a where (a->>'id')::bigint=emp and a->>'active'='true' and a->>'role'='employee') then perform aqarak_internal.contact_event(emp,k,entity,case when event_key is not null then event_key||':'||emp::text end);end if;
end; $$;
create function aqarak_internal.notify_operation() returns trigger language plpgsql security definer set search_path='' as $$
declare p jsonb;deal bigint;customer bigint;emp bigint;i aqarak_internal.re_investments;
begin
 case tg_table_name
 when 're_contracts' then
  perform aqarak_internal.notify_deal(new.deal_id,'contract_active',new.id,'contract:'||new.id);
 when 're_collection' then
  select c.deal_id into deal from aqarak_internal.re_contracts c join aqarak_internal.re_installments t on t.contract_id=c.id where t.id=new.installment_id;
  perform aqarak_internal.notify_deal(deal,'payment_confirmed',new.id,'payment:'||new.id);
 when 're_investments' then
  perform aqarak_internal.contact_event(new.customer_account,'investment_active',new.id,'investment:'||new.id||':'||new.customer_account);
  if new.employee_account is not null then perform aqarak_internal.contact_event(new.employee_account,'investment_active',new.id,'investment:'||new.id||':'||new.employee_account);end if;
 when 're_investment_receipts' then
  select * into strict i from aqarak_internal.re_investments x where x.id=new.investment_id;
  perform aqarak_internal.contact_event(i.customer_account,'investment_payment_confirmed',new.id,'investment-payment:'||new.id||':'||i.customer_account);
 when 're_reservations' then
  select payload into strict p from aqarak_internal.demo_state where id=1;
  if tg_op='INSERT' then
   for emp in select (a->>'id')::bigint from jsonb_array_elements(p->'accounts') a where a->>'role'='manager' and a->>'active'='true' loop
    perform aqarak_internal.contact_event(emp,'reservation_pending',new.id,'reservation-new:'||new.id||':'||emp);
   end loop;
  elsif new.status<>old.status then
   perform aqarak_internal.contact_event(new.customer_account,'reservation_'||new.status,new.id,'reservation-'||new.status||':'||new.id||':'||new.customer_account);
  end if;
 else null;
 end case;
 return new;
end; $$;
create trigger re_contract_notice after insert on aqarak_internal.re_contracts for each row execute function aqarak_internal.notify_operation();
create trigger re_collection_notice after insert on aqarak_internal.re_collection for each row execute function aqarak_internal.notify_operation();
create trigger re_investment_notice after insert on aqarak_internal.re_investments for each row execute function aqarak_internal.notify_operation();
create trigger re_investment_receipt_notice after insert on aqarak_internal.re_investment_receipts for each row execute function aqarak_internal.notify_operation();
create trigger re_reservation_notice after insert or update of status on aqarak_internal.re_reservations for each row execute function aqarak_internal.notify_operation();
create function public.aqarak_due_reminders() returns integer language plpgsql security definer set search_path='' as $$
declare ctx jsonb:=aqarak_internal.ws_context();a jsonb:=ctx->'actor';uid bigint:=(a->>'id')::bigint;r text:=a->>'role';today date:=(now() at time zone 'Asia/Amman')::date;data jsonb;c jsonb;i jsonb;k text;cnt int:=0;
begin
 if r not in('manager','employee','accountant','customer') then raise exception 'Not authorized' using errcode='42501';end if;
 if exists(select 1 from aqarak_internal.re_notification_preferences x where x.actor_id=uid and not x.reminders) then return 0;end if;
 data:=public.aqarak_expansion_read();
 for c in select x from jsonb_array_elements(data->'contracts') x where x->>'archived_at' is null loop
  if c->>'end_date' is not null and (c->>'end_date')::date between today and today+30 then
   perform aqarak_internal.contact_event(uid,'contract_expiry',(c->>'id')::bigint,'expiry:'||uid||':'||(c->>'id')||':'||today);cnt:=cnt+1;
  end if;
  for i in select x from jsonb_array_elements(c->'installments') x where (x->>'paid')::numeric<(x->>'amount')::numeric and (x->>'due_date')::date<=today+7 loop
   k:=case when (i->>'due_date')::date<today then 'installment_overdue' else 'installment_due' end;
   perform aqarak_internal.contact_event(uid,k,(i->>'id')::bigint,'due:'||uid||':'||(i->>'id')||':'||today);cnt:=cnt+1;
  end loop;
 end loop;
 return cnt;
end; $$;
create function public.aqarak_notice_send(p_recipient bigint,p_role text,p_title text) returns bigint language plpgsql security definer set search_path='' as $$
declare ctx jsonb:=aqarak_internal.ws_context();p jsonb:=ctx->'payload';a jsonb:=ctx->'actor';uid bigint:=(a->>'id')::bigint;aid bigint;out_id bigint;
begin
 if a->>'role'<>'manager' or (p_recipient is null and coalesce(p_role,'') not in('customer','employee','accountant','manager')) or coalesce(length(btrim(p_title)),0) not between 1 and 160 then raise exception 'Not authorized or invalid notice' using errcode='42501';end if;
 if p_recipient is not null and not exists(select 1 from jsonb_array_elements(p->'accounts') x where (x->>'id')::bigint=p_recipient and x->>'active'='true' and x->>'role' in('customer','employee','accountant','manager')) then raise exception 'Invalid recipient';end if;
 -- The low-sensitivity announcement title is stored separately from event rows.
 insert into aqarak_internal.re_announcements(title,sent_by) values(btrim(p_title),uid) returning id into out_id;
 for aid in select (x->>'id')::bigint from jsonb_array_elements(p->'accounts') x where x->>'active'='true' and x->>'role' in('customer','employee','accountant','manager') and ((p_recipient is not null and (x->>'id')::bigint=p_recipient) or (p_recipient is null and x->>'role'=p_role)) loop
  perform aqarak_internal.contact_event(aid,'announcement',out_id,'announcement:'||out_id||':'||aid);
 end loop;
 return out_id;
end; $$;
create table aqarak_internal.re_announcements(id bigint generated always as identity primary key,title text not null check(length(title) between 1 and 160),sent_by bigint not null,created_at timestamptz not null default now());
alter table aqarak_internal.re_announcements enable row level security;
revoke all on aqarak_internal.re_announcements from public,anon,authenticated;
create function public.aqarak_notice_read(p_id bigint) returns text language plpgsql security definer set search_path='' as $$
declare uid bigint:=public.aqarak_contact_self();result text;
begin
 if uid is null or not exists(select 1 from public.aqarak_contact_events x where x.recipient=uid and x.kind='announcement' and x.entity_id=p_id) then raise exception 'Not authorized' using errcode='42501';end if;
 select title into result from aqarak_internal.re_announcements where id=p_id;return result;
end; $$;
revoke execute on function aqarak_internal.notify_deal(bigint,text,bigint,text),aqarak_internal.notify_operation(),public.aqarak_due_reminders(),public.aqarak_notice_send(bigint,text,text),public.aqarak_notice_read(bigint) from public,anon,authenticated;
grant execute on function public.aqarak_due_reminders(),public.aqarak_notice_send(bigint,text,text),public.aqarak_notice_read(bigint) to authenticated;
commit;
