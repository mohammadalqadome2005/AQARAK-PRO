-- Additive migration. Requires the existing AQARAK v5 actor and demo_state.
-- Apply only after backup and isolated PostgreSQL acceptance tests.
begin;
create table aqarak_internal.re_projects (
 id bigint generated always as identity primary key,
 name text not null check (length(btrim(name)) between 1 and 120),
 location text not null check (length(btrim(location)) between 1 and 160),
 developer text not null check (length(btrim(developer)) between 1 and 120),
 created_at timestamptz not null default now()
);
create table aqarak_internal.re_project_units (
 property_id bigint primary key,
 project_id bigint not null references aqarak_internal.re_projects(id),
 linked_at timestamptz not null default now()
);
create index re_units_project on aqarak_internal.re_project_units(project_id);
create table aqarak_internal.re_contracts (
 id bigint generated always as identity primary key,
 deal_id bigint not null unique,
 kind text not null check (kind in ('sale','rent','investment')),
 total numeric(14,3) not null check (total>0),
 down_payment numeric(14,3) not null check (down_payment>=0 and down_payment<=total),
 start_date date not null,
 end_date date check (end_date>=start_date),
 archived_at timestamptz,
 created_at timestamptz not null default now()
);
create table aqarak_internal.re_installments (
 id bigint generated always as identity primary key,
 contract_id bigint not null references aqarak_internal.re_contracts(id),
 sequence_no integer not null check (sequence_no>=0),
 due_date date not null,
 amount numeric(14,3) not null check (amount>0),
 unique(contract_id,sequence_no)
);
create table aqarak_internal.re_collection (
 id bigint generated always as identity primary key,
 installment_id bigint not null references aqarak_internal.re_installments(id),
 request_id uuid not null unique,
 amount numeric(14,3) not null check (amount>0),
 recorded_by bigint not null,
 recorded_at timestamptz not null default now()
);
create index re_collection_installment on aqarak_internal.re_collection(installment_id);
create table aqarak_internal.re_audit (
 id bigint generated always as identity primary key,
 actor_id bigint not null,
 event text not null,
 entity_id bigint not null,
 occurred_at timestamptz not null default now()
);
-- Private tables are only reachable via narrow RPCs; no direct client grants.
alter table aqarak_internal.re_projects enable row level security;
alter table aqarak_internal.re_project_units enable row level security;
alter table aqarak_internal.re_contracts enable row level security;
alter table aqarak_internal.re_installments enable row level security;
alter table aqarak_internal.re_collection enable row level security;
alter table aqarak_internal.re_audit enable row level security;
revoke all on aqarak_internal.re_projects,aqarak_internal.re_project_units,aqarak_internal.re_contracts,aqarak_internal.re_installments,aqarak_internal.re_collection,aqarak_internal.re_audit from public,anon,authenticated;
-- Keep the existing identity/active-account validation; never trust UI-supplied roles.
create function public.aqarak_expansion_read() returns jsonb
language plpgsql security definer set search_path='' as $$
declare p jsonb; a jsonb; r text; uid bigint; u text; d jsonb; contracts jsonb; projects jsonb;
begin
 select payload into strict p from aqarak_internal.demo_state where id=1;
 a:=aqarak_internal.actor(p); r:=a->>'role'; uid:=(a->>'id')::bigint; u:=a->>'username';
 if r not in ('manager','employee','accountant','customer') then
  raise exception 'Not authorized' using errcode='42501';
 end if;
 select coalesce(jsonb_agg(x),'[]') into d from jsonb_array_elements(p->'deals') x
 where r in ('manager','accountant') or (r='employee' and (x->>'employee_id')::bigint=uid)
 or (r='customer' and exists(select 1 from jsonb_array_elements(p->'customers') c where c->'id'=x->'customer_id' and c->>'account'=u));
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',c.id,'deal_id',c.deal_id,'kind',c.kind,'title',x->>'title','total',c.total,
  'down_payment',c.down_payment,'start_date',c.start_date,'end_date',c.end_date,'archived_at',c.archived_at,
  'project_id',(select pu.project_id from aqarak_internal.re_project_units pu where pu.property_id=(x->>'property_id')::bigint),
  'installments',(select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'sequence',i.sequence_no,'due_date',i.due_date,'amount',i.amount,
    'paid',(select coalesce(sum(t.amount),0) from aqarak_internal.re_collection t where t.installment_id=i.id),
    'receipts',(select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'amount',t.amount,'recorded_at',t.recorded_at) order by t.id),'[]') from aqarak_internal.re_collection t where t.installment_id=i.id)
  ) order by i.sequence_no),'[]') from aqarak_internal.re_installments i where i.contract_id=c.id)
 ) order by c.id),'[]') into contracts
 from aqarak_internal.re_contracts c join lateral jsonb_array_elements(d) x on (x->>'id')::bigint=c.deal_id;
 projects:='[]';
 if r in ('manager','employee') then
 select coalesce(jsonb_agg(jsonb_build_object('id',j.id,'name',j.name,'location',j.location,'developer',j.developer,
  'units',(select coalesce(jsonb_agg(jsonb_build_object('id',x->'id','title',x->>'title','status',x->>'status','price',x->'price') order by pu.property_id),'[]')
   from aqarak_internal.re_project_units pu join lateral jsonb_array_elements(p->'properties') x on (x->>'id')::bigint=pu.property_id where pu.project_id=j.id)
 ) order by j.id),'[]') into projects from aqarak_internal.re_projects j;
 end if;
 return jsonb_build_object('contracts',contracts,'projects',projects);
end; $$;

create function public.aqarak_expansion_write(p_action text,p_data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare p jsonb; a jsonb; r text; uid bigint; obj jsonb; cid bigint; did bigint; pid bigint; n integer; i integer; step_months integer;
 total numeric; down numeric; remain numeric; amount numeric; fils bigint; base_fils bigint; remainder bigint;
 first_due date; started date; ended date; kind text; instal aqarak_internal.re_installments%rowtype;
 contract aqarak_internal.re_contracts%rowtype; prior aqarak_internal.re_collection%rowtype; req uuid; paid numeric;
begin
 select payload into strict p from aqarak_internal.demo_state where id=1;
 a:=aqarak_internal.actor(p); r:=a->>'role'; uid:=(a->>'id')::bigint;
 if p_action is null or p_data is null or jsonb_typeof(p_data)<>'object' then raise exception 'Invalid request'; end if;
 if p_action in ('project_create','unit_link','contract_create','contract_archive') and r<>'manager' then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_action='payment_record' and r not in ('manager','accountant') then raise exception 'Not authorized' using errcode='42501'; end if;
 case p_action
 when 'project_create' then
  insert into aqarak_internal.re_projects(name,location,developer) values(btrim(p_data->>'name'),btrim(p_data->>'location'),btrim(p_data->>'developer')) returning id into cid;
 when 'unit_link' then
  pid:=(p_data->>'property_id')::bigint; cid:=(p_data->>'project_id')::bigint;
  if not exists(select 1 from jsonb_array_elements(p->'properties') x where (x->>'id')::bigint=pid) then raise exception 'Property not found'; end if;
  insert into aqarak_internal.re_project_units(property_id,project_id) values(pid,cid);
 when 'contract_create' then
  did:=(p_data->>'deal_id')::bigint; kind:=p_data->>'kind'; down:=(p_data->>'down_payment')::numeric;
  n:=(p_data->>'count')::integer; step_months:=(p_data->>'months')::integer; first_due:=(p_data->>'first_due')::date;
  select x into obj from jsonb_array_elements(p->'deals') x where (x->>'id')::bigint=did;
  if obj is null then raise exception 'Deal not found'; end if;
  total:=case when obj->>'kind'='rent' then (p_data->>'rental_total')::numeric else (obj->>'amount')::numeric end; started:=(obj->>'date')::date; ended:=nullif(obj->>'end_date','')::date;
  if kind is null or (kind='rent' and ended is null) or not(kind=obj->>'kind' or (kind='investment' and obj->>'kind'='sale')) then raise exception 'Invalid contract type'; end if;
  if total is null or total<=0 or total>99999999999 or total<>round(total,3) or down is null or down<0 or down>total or down<>round(down,3)
   or n is null or n<0 or n>120 or step_months is null or step_months not in (1,3,12)
   or first_due is null or first_due<started or first_due>started+interval '30 years' then raise exception 'Invalid schedule'; end if;
  remain:=total-down; fils:=(remain*1000)::bigint;
  if (remain=0 and n<>0) or (remain>0 and (n=0 or n>fils)) then raise exception 'Invalid installment count'; end if;
  if n>0 and first_due+make_interval(months=>step_months*(n-1))>started+interval '30 years' then raise exception 'Schedule exceeds maximum duration'; end if;
  if ended is not null and first_due+make_interval(months=>step_months*greatest(n-1,0))>ended then raise exception 'Schedule extends beyond contract end'; end if;
  insert into aqarak_internal.re_contracts(deal_id,kind,total,down_payment,start_date,end_date) values(did,kind,total,down,started,ended) returning id into cid;
  if down>0 then
   insert into aqarak_internal.re_installments(contract_id,sequence_no,due_date,amount) values(cid,0,started,down);
  end if;
  if n>0 then
   base_fils:=fils/n; remainder:=fils%n;
   for i in 1..n loop
    insert into aqarak_internal.re_installments(contract_id,sequence_no,due_date,amount)
     values(cid,i,(first_due+make_interval(months=>step_months*(i-1)))::date,(base_fils+case when i=n then remainder else 0 end)/1000.0);
   end loop;
  end if;
 when 'payment_record' then
  pid:=(p_data->>'installment_id')::bigint; req:=(p_data->>'request_id')::uuid; amount:=(p_data->>'amount')::numeric;
  if req is null or amount is null or amount<=0 or amount<>round(amount,3) then raise exception 'Invalid payment'; end if;
  -- Lock contract, then installment, consistently with archive.
  select * into instal from aqarak_internal.re_installments where id=pid;
  if not found then raise exception 'Installment not found'; end if;
  select * into strict contract from aqarak_internal.re_contracts where id=instal.contract_id for update;
  select * into strict instal from aqarak_internal.re_installments where id=pid for update;
  select * into prior from aqarak_internal.re_collection where request_id=req;
  if found then
   if prior.installment_id<>pid or prior.amount<>amount or prior.recorded_by<>uid then raise exception 'Request ID reused'; end if;
   return jsonb_build_object('id',prior.id,'replayed',true);
  end if;
  if contract.archived_at is not null then raise exception 'Contract archived'; end if;
  select coalesce(sum(t.amount),0) into paid from aqarak_internal.re_collection t where t.installment_id=pid;
  if paid+amount>instal.amount then raise exception 'Amount exceeds outstanding balance'; end if;
  insert into aqarak_internal.re_collection(installment_id,request_id,amount,recorded_by) values(pid,req,amount,uid) returning id into cid;
 when 'contract_archive' then
  cid:=(p_data->>'contract_id')::bigint;
  select * into strict contract from aqarak_internal.re_contracts where id=cid for update;
  if contract.archived_at is not null then return jsonb_build_object('id',cid,'replayed',true); end if;
  select coalesce(sum(t.amount),0) into paid from aqarak_internal.re_collection t join aqarak_internal.re_installments q on q.id=t.installment_id where q.contract_id=cid;
  if paid<>contract.total then raise exception 'Outstanding balance'; end if;
  if contract.end_date is not null and contract.end_date>current_date then raise exception 'Contract has not ended'; end if;
  update aqarak_internal.re_contracts set archived_at=now() where id=cid;
 else raise exception 'Invalid action';
 end case;
 insert into aqarak_internal.re_audit(actor_id,event,entity_id) values(uid,p_action,cid);
 return jsonb_build_object('id',cid,'replayed',false);
end; $$;
revoke execute on function public.aqarak_expansion_read() from public,anon,authenticated;
revoke execute on function public.aqarak_expansion_write(text,jsonb) from public,anon,authenticated;
grant execute on function public.aqarak_expansion_read() to authenticated;
grant execute on function public.aqarak_expansion_write(text,jsonb) to authenticated;
-- A narrow active-role check for the optional AI Edge Function.
create function public.aqarak_ai_permission() returns boolean
language plpgsql security definer set search_path='' as $$
declare p jsonb; a jsonb;
begin
 select payload into strict p from aqarak_internal.demo_state where id=1;
 a:=aqarak_internal.actor(p);
 return coalesce(a->>'role' in ('admin','manager','employee'),false);
end; $$;
revoke execute on function public.aqarak_ai_permission() from public,anon,authenticated;
grant execute on function public.aqarak_ai_permission() to authenticated;
-- Private per-actor quota. A provider request consumes one slot, including failures;
-- no client-side switching of account role, quota or provider.
create table aqarak_internal.re_ai_quota (
 actor_id bigint not null,
 usage_day date not null,
 minute_bucket timestamptz not null,
 daily_count integer not null check(daily_count between 1 and 50),
 minute_count integer not null check(minute_count between 1 and 10),
 primary key(actor_id,usage_day)
);
alter table aqarak_internal.re_ai_quota enable row level security;
revoke all on aqarak_internal.re_ai_quota from public,anon,authenticated;
create function public.aqarak_ai_take_quota() returns boolean
language plpgsql security definer set search_path='' as $$
declare p jsonb; a jsonb; uid bigint; ts timestamptz:=statement_timestamp(); bucket timestamptz; d date; accepted integer;
begin
 select payload into strict p from aqarak_internal.demo_state where id=1;
 a:=aqarak_internal.actor(p);
 if a->>'role' not in ('admin','manager','employee') then
  raise exception 'Not authorized' using errcode='42501';
 end if;
 uid:=(a->>'id')::bigint; d:=(ts at time zone 'UTC')::date; bucket:=date_trunc('minute',ts);
 insert into aqarak_internal.re_ai_quota as q(actor_id,usage_day,minute_bucket,daily_count,minute_count)
 values(uid,d,bucket,1,1)
 on conflict(actor_id,usage_day) do update set daily_count=q.daily_count+1,
  minute_count=case when q.minute_bucket=bucket then q.minute_count+1 else 1 end,
  minute_bucket=bucket
 where q.daily_count<50 and (q.minute_bucket<>bucket or q.minute_count<10)
 returning daily_count into accepted;
 return accepted is not null;
end; $$;
revoke execute on function public.aqarak_ai_take_quota() from public,anon,authenticated;
grant execute on function public.aqarak_ai_take_quota() to authenticated;
commit;
