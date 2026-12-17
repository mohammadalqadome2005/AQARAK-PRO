-- Additive workspace operations. Existing catalog, deal, commission, and payment ledgers stay intact.
begin;
alter table aqarak_internal.re_projects add column description text not null default '' check(length(description)<=2000);
create table aqarak_internal.re_investments (
 id bigint generated always as identity primary key,
 customer_account bigint not null, employee_account bigint,
 property_id bigint, project_id bigint references aqarak_internal.re_projects(id),
 contract_id bigint unique references aqarak_internal.re_contracts(id),
 title text not null check(length(btrim(title)) between 1 and 160),
 commitment numeric(14,3) not null check(commitment>0),
 status text not null default 'active' check(status in ('active','completed','cancelled')),
 created_at timestamptz not null default now(),
 check(property_id is not null or project_id is not null or contract_id is not null)
);
create table aqarak_internal.re_investment_receipts (
 id bigint generated always as identity primary key,
 investment_id bigint not null references aqarak_internal.re_investments(id),
 request_id uuid not null unique,
 amount numeric(14,3) not null check(amount>0),
 recorded_by bigint not null, recorded_at timestamptz not null default now()
);
create index re_investment_receipts_parent on aqarak_internal.re_investment_receipts(investment_id);
create table aqarak_internal.re_reservations (
 id bigint generated always as identity primary key,
 property_id bigint not null, project_id bigint not null references aqarak_internal.re_projects(id),
 customer_account bigint not null, note text not null default '' check(length(note)<=500),
 status text not null default 'pending' check(status in ('pending','approved','rejected','cancelled')),
 created_at timestamptz not null default now(), changed_at timestamptz not null default now()
);
create unique index re_reservation_one_approved on aqarak_internal.re_reservations(property_id) where status='approved';
create unique index re_reservation_one_request on aqarak_internal.re_reservations(property_id,customer_account) where status in ('pending','approved');
create table aqarak_internal.re_documents (
 id bigint generated always as identity primary key,
 contract_id bigint references aqarak_internal.re_contracts(id),
 project_id bigint references aqarak_internal.re_projects(id),
 filename text not null check(length(filename) between 1 and 120),
 media_type text not null check(media_type in('application/pdf','image/png','image/jpeg','image/webp','text/plain','text/csv')),
 blob bytea not null check(octet_length(blob) between 1 and 1048576),
 uploaded_by bigint not null, created_at timestamptz not null default now(),
 check(num_nonnulls(contract_id,project_id)=1)
);
create table aqarak_internal.re_changes (
 id bigint generated always as identity primary key,
 actor_id bigint not null, event text not null, entity_id bigint not null,
 before_data jsonb, after_data jsonb, occurred_at timestamptz not null default now()
);
-- Private schema, RLS defense in depth; only explicit verified RPCs can access.
alter table aqarak_internal.re_investments enable row level security;
alter table aqarak_internal.re_investment_receipts enable row level security;
alter table aqarak_internal.re_reservations enable row level security;
alter table aqarak_internal.re_documents enable row level security;
alter table aqarak_internal.re_changes enable row level security;
revoke all on aqarak_internal.re_investments,aqarak_internal.re_investment_receipts,aqarak_internal.re_reservations,aqarak_internal.re_documents,aqarak_internal.re_changes from public,anon,authenticated;
-- Fail closed if additional offices appear before the legacy role schema supports office-scoped staff identities.
create function aqarak_internal.ws_context() returns jsonb
language plpgsql security definer set search_path='' as $$
declare p jsonb; a jsonb;
begin
 select payload into strict p from aqarak_internal.demo_state where id=1;
 a:=aqarak_internal.actor(p);
 if (select count(distinct office) from (
  select x->>'office_id' office from jsonb_array_elements(p->'properties') x
  union select x->>'office_id' from jsonb_array_elements(p->'deals') x
  union select x->>'office_id' from jsonb_array_elements(p->'customers') x
 ) t where office is not null)>1 then raise exception 'Multi-office identity scope not configured' using errcode='42501';end if;
 return jsonb_build_object('payload',p,'actor',a);
end; $$;
revoke execute on function aqarak_internal.ws_context() from public,anon,authenticated;
create function aqarak_internal.ws_deal_visible(p jsonb,a jsonb,d jsonb) returns boolean
language sql stable set search_path='' as $$
select coalesce(d is not null and (a->>'role' in ('manager','accountant') or
 (a->>'role'='employee' and d->>'employee_id'=a->>'id') or
 (a->>'role'='customer' and exists(select 1 from jsonb_array_elements(p->'customers') c where c->'id'=d->'customer_id' and c->>'account'=a->>'username'))),false)
$$;
revoke execute on function aqarak_internal.ws_deal_visible(jsonb,jsonb,jsonb) from public,anon,authenticated;
-- All scoped data are generated server-side, never by a user-provided ID or role.
create function public.aqarak_workspace_read() returns jsonb
language plpgsql security definer set search_path='' as $$
declare ctx jsonb:=aqarak_internal.ws_context(); p jsonb:=ctx->'payload';a jsonb:=ctx->'actor';r text:=a->>'role';uid bigint:=(a->>'id')::bigint; items jsonb;projs jsonb;res jsonb;docs jsonb;choices jsonb;report jsonb;contracts jsonb;
begin
 if r not in ('manager','employee','accountant','customer') then raise exception 'Not authorized' using errcode='42501';end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'title',i.title,'customer_account',case when r='customer' then null else i.customer_account end,'property_id',i.property_id,'project_id',i.project_id,'contract_id',i.contract_id,'commitment',i.commitment,'status',i.status,'paid',case when i.contract_id is null then (select coalesce(sum(t.amount),0) from aqarak_internal.re_investment_receipts t where t.investment_id=i.id) else (select coalesce(sum(t.amount),0) from aqarak_internal.re_collection t join aqarak_internal.re_installments q on q.id=t.installment_id where q.contract_id=i.contract_id) end,'receipts',case when i.contract_id is null then (select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'amount',t.amount,'recorded_at',t.recorded_at) order by t.id),'[]') from aqarak_internal.re_investment_receipts t where t.investment_id=i.id) else (select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'amount',t.amount,'recorded_at',t.recorded_at) order by t.id),'[]') from aqarak_internal.re_collection t join aqarak_internal.re_installments q on q.id=t.installment_id where q.contract_id=i.contract_id) end) order by i.id),'[]') into items from aqarak_internal.re_investments i where r in ('manager','accountant') or (r='customer' and i.customer_account=uid) or (r='employee' and i.employee_account=uid);
 select coalesce(jsonb_agg(jsonb_build_object('id',j.id,'name',j.name,'location',j.location,'developer',j.developer,'description',j.description,'units',(select coalesce(jsonb_agg(jsonb_build_object('id',x->'id','title',x->>'title','price',x->'price','status',case when exists(select 1 from aqarak_internal.re_reservations rr where rr.property_id=pu.property_id and rr.status='approved') and x->>'status'='available' then 'reserved' else x->>'status' end) order by pu.property_id),'[]') from aqarak_internal.re_project_units pu join lateral jsonb_array_elements(p->'properties') x on (x->>'id')::bigint=pu.property_id where pu.project_id=j.id and (r<>'customer' or x->>'status'='available' or exists(select 1 from aqarak_internal.re_reservations rr where rr.property_id=pu.property_id and rr.customer_account=uid))) ) order by j.id),'[]') into projs from aqarak_internal.re_projects j where r in ('manager','employee','customer');
 select coalesce(jsonb_agg(jsonb_build_object('id',rr.id,'property_id',rr.property_id,'project_id',rr.project_id,'status',rr.status,'note',rr.note,'created_at',rr.created_at,'customer_account',case when r='manager' then rr.customer_account else null end) order by rr.id desc),'[]') into res from aqarak_internal.re_reservations rr where r='manager' or (r='customer' and rr.customer_account=uid);
 select coalesce(jsonb_agg(jsonb_build_object('id',doc.id,'contract_id',doc.contract_id,'project_id',doc.project_id,'filename',doc.filename,'media_type',doc.media_type,'bytes',octet_length(doc.blob),'created_at',doc.created_at) order by doc.id),'[]') into docs from aqarak_internal.re_documents doc
 left join aqarak_internal.re_contracts c on c.id=doc.contract_id
 left join lateral jsonb_array_elements(p->'deals') d on (d->>'id')::bigint=c.deal_id
 where (doc.project_id is not null and r in ('manager','employee','customer')) or (doc.contract_id is not null and aqarak_internal.ws_deal_visible(p,a,d));
 choices:='[]'; if r='manager' then select coalesce(jsonb_agg(jsonb_build_object('id',x->'id','name',x->>'name','role',x->>'role')),'[]') into choices from jsonb_array_elements(p->'accounts') x where x->>'active'='true' and x->>'role' in ('customer','employee'); end if;
 contracts:=public.aqarak_expansion_read()->'contracts';
 -- Keep real-estate principal and independent investments separate from legacy office commissions.
 report:=jsonb_build_object('contracts',contracts,'independent_investments',(select coalesce(jsonb_agg(x),'[]') from jsonb_array_elements(items) x where x->>'contract_id' is null));
 return jsonb_build_object('projects',projs,'investments',items,'reservations',res,'documents',docs,'choices',choices,'report',report);
end; $$;
create function public.aqarak_workspace_write(p_action text,p_data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare ctx jsonb:=aqarak_internal.ws_context();p jsonb:=ctx->'payload';a jsonb:=ctx->'actor';r text:=a->>'role';uid bigint:=(a->>'id')::bigint;
 out_id bigint;pid bigint;jid bigint;cid bigint;cust bigint;emp bigint;investment aqarak_internal.re_investments%rowtype;rr aqarak_internal.re_reservations%rowtype;c aqarak_internal.re_contracts%rowtype;req uuid;prior aqarak_internal.re_investment_receipts%rowtype;amount numeric;paid numeric;desired text;d jsonb;old jsonb;file bytea;mt text;fn text;sch jsonb;row jsonb;seq int;total numeric;
begin
 if jsonb_typeof(p_data) is distinct from 'object' then raise exception 'Invalid request';end if;
 if p_action in ('project_edit','investment_create','investment_status','reservation_review','document_upload','contract_reschedule') and r<>'manager' then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='investment_payment' and r not in ('manager','accountant') then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action in ('reservation_create','reservation_cancel') and r<>'customer' then raise exception 'Not authorized' using errcode='42501';end if;
 case p_action
 when 'project_edit' then
  out_id:=(p_data->>'id')::bigint;
  select to_jsonb(j) into strict old from aqarak_internal.re_projects j where j.id=out_id for update;
  update aqarak_internal.re_projects set name=btrim(p_data->>'name'),location=btrim(p_data->>'location'),developer=btrim(p_data->>'developer'),description=coalesce(p_data->>'description','') where re_projects.id=out_id;
 when 'investment_create' then
  cust:=(p_data->>'customer_account')::bigint;emp:=nullif(p_data->>'employee_account','')::bigint;pid:=nullif(p_data->>'property_id','')::bigint;jid:=nullif(p_data->>'project_id','')::bigint;cid:=nullif(p_data->>'contract_id','')::bigint;
  if not exists(select 1 from jsonb_array_elements(p->'accounts') x where (x->>'id')::bigint=cust and x->>'role'='customer' and x->>'active'='true') then raise exception 'Invalid customer';end if;
  if emp is not null and not exists(select 1 from jsonb_array_elements(p->'accounts') x where (x->>'id')::bigint=emp and x->>'role'='employee' and x->>'active'='true') then raise exception 'Invalid employee';end if;
  if pid is not null and not exists(select 1 from jsonb_array_elements(p->'properties') x where (x->>'id')::bigint=pid) then raise exception 'Invalid property';end if;
  if pid is not null and jid is not null and not exists(select 1 from aqarak_internal.re_project_units u where u.property_id=pid and u.project_id=jid) then raise exception 'Unit not linked to project';end if;
  if cid is not null then
   select * into strict c from aqarak_internal.re_contracts t where t.id=cid;
   select x into d from jsonb_array_elements(p->'deals') x where (x->>'id')::bigint=c.deal_id;
   if c.kind<>'investment' or d is null or not exists(select 1 from jsonb_array_elements(p->'customers') x join lateral jsonb_array_elements(p->'accounts') b on b->>'username'=x->>'account' where x->'id'=d->'customer_id' and (b->>'id')::bigint=cust) or (pid is not null and pid<>(d->>'property_id')::bigint) or (emp is not null and emp<>(d->>'employee_id')::bigint) then raise exception 'Contract ownership mismatch';end if;
   pid:=(d->>'property_id')::bigint;emp:=(d->>'employee_id')::bigint;total:=c.total;
   if jid is not null and not exists(select 1 from aqarak_internal.re_project_units u where u.property_id=pid and u.project_id=jid) then raise exception 'Contract project mismatch';end if;
  else total:=(p_data->>'commitment')::numeric;end if;
  if total is null or total<=0 or total<>round(total,3) then raise exception 'Invalid commitment';end if;
  insert into aqarak_internal.re_investments(customer_account,employee_account,property_id,project_id,contract_id,title,commitment) values(cust,emp,pid,jid,cid,btrim(p_data->>'title'),total) returning re_investments.id into out_id;
 when 'investment_payment' then
  cid:=(p_data->>'investment_id')::bigint;req:=(p_data->>'request_id')::uuid;amount:=(p_data->>'amount')::numeric;
  if req is null or amount is null or amount<=0 or amount<>round(amount,3) then raise exception 'Invalid amount';end if;
  select * into strict investment from aqarak_internal.re_investments i where i.id=cid for update;
  select * into prior from aqarak_internal.re_investment_receipts t where t.request_id=req;
  if found then if prior.investment_id<>cid or prior.amount<>amount or prior.recorded_by<>uid then raise exception 'Request ID reused';end if;return jsonb_build_object('id',prior.id,'replayed',true);end if;
  if investment.contract_id is not null then raise exception 'Use contract installments; duplicate ledger prohibited';end if;
  if investment.status<>'active' then raise exception 'Investment inactive';end if;
  select coalesce(sum(t.amount),0) into paid from aqarak_internal.re_investment_receipts t where t.investment_id=cid;
  if paid+amount>investment.commitment then raise exception 'Amount exceeds outstanding balance';end if;
  insert into aqarak_internal.re_investment_receipts(investment_id,request_id,amount,recorded_by) values(cid,req,amount,uid) returning re_investment_receipts.id into out_id;
 when 'investment_status' then
  out_id:=(p_data->>'id')::bigint;desired:=p_data->>'status';
  select * into strict investment from aqarak_internal.re_investments i where i.id=out_id for update;
  if investment.contract_id is not null then
   select coalesce(sum(t.amount),0) into paid from aqarak_internal.re_collection t join aqarak_internal.re_installments q on q.id=t.installment_id where q.contract_id=investment.contract_id;
  else select coalesce(sum(t.amount),0) into paid from aqarak_internal.re_investment_receipts t where t.investment_id=out_id;end if;
  if investment.status<>'active' or desired not in ('completed','cancelled') or (desired='completed' and paid<>investment.commitment) or (desired='cancelled' and (paid<>0 or investment.contract_id is not null)) then raise exception 'Invalid investment status transition';end if;
  old:=to_jsonb(investment);update aqarak_internal.re_investments set status=desired where re_investments.id=out_id;
 when 'reservation_create' then
  pid:=(p_data->>'property_id')::bigint;
  select u.project_id into strict jid from aqarak_internal.re_project_units u where u.property_id=pid for update;
  if not exists(select 1 from jsonb_array_elements(p->'properties') x where (x->>'id')::bigint=pid and x->>'status'='available') or exists(select 1 from aqarak_internal.re_reservations x where x.property_id=pid and x.status='approved') then raise exception 'Unit not available';end if;
  insert into aqarak_internal.re_reservations(property_id,project_id,customer_account,note) values(pid,jid,uid,coalesce(p_data->>'note','')) returning re_reservations.id into out_id;
 when 'reservation_review' then
  out_id:=(p_data->>'id')::bigint;desired:=p_data->>'status';
  select * into strict rr from aqarak_internal.re_reservations x where x.id=out_id for update;
  if rr.status<>'pending' or desired not in ('approved','rejected') then raise exception 'Invalid reservation transition';end if;
  if desired='approved' and not exists(select 1 from jsonb_array_elements(p->'properties') x where (x->>'id')::bigint=rr.property_id and x->>'status'='available') then raise exception 'Unit no longer available';end if;
  old:=to_jsonb(rr);update aqarak_internal.re_reservations set status=desired,changed_at=now() where re_reservations.id=out_id;
 when 'reservation_cancel' then
  out_id:=(p_data->>'id')::bigint;
  select * into strict rr from aqarak_internal.re_reservations x where x.id=out_id and x.customer_account=uid for update;
  if rr.status not in ('pending','approved') then raise exception 'Invalid reservation transition';end if;
  old:=to_jsonb(rr);update aqarak_internal.re_reservations set status='cancelled',changed_at=now() where re_reservations.id=out_id;
 when 'document_upload' then
  cid:=nullif(p_data->>'contract_id','')::bigint;jid:=nullif(p_data->>'project_id','')::bigint;fn:=btrim(p_data->>'filename');mt:=p_data->>'media_type';
  if num_nonnulls(cid,jid)<>1 or fn is null or (fn~'[[:cntrl:]/]' or position(chr(92) in fn)>0) or length(coalesce(p_data->>'base64',''))>1398104 then raise exception 'Invalid document';end if;
  file:=decode(p_data->>'base64','base64');
  if jid is not null and mt not in ('image/png','image/jpeg','image/webp') then raise exception 'Project gallery accepts images only';end if;
  if mt='application/pdf' and substring(file from 1 for 5)<>decode('255044462d','hex') then raise exception 'Invalid PDF';end if;
  if mt='image/png' and substring(file from 1 for 8)<>decode('89504e470d0a1a0a','hex') then raise exception 'Invalid PNG';end if;
  if mt='image/jpeg' and substring(file from 1 for 3)<>decode('ffd8ff','hex') then raise exception 'Invalid JPEG';end if;
  if mt='image/webp' and (substring(file from 1 for 4)<>decode('52494646','hex') or substring(file from 9 for 4)<>decode('57454250','hex')) then raise exception 'Invalid WebP';end if;
  if (select count(*) from aqarak_internal.re_documents x where x.uploaded_by=uid)>=100 then raise exception 'Document quota reached';end if;
  insert into aqarak_internal.re_documents(contract_id,project_id,filename,media_type,blob,uploaded_by) values(cid,jid,fn,mt,file,uid) returning re_documents.id into out_id;
 when 'contract_reschedule' then
  out_id:=(p_data->>'id')::bigint;sch:=p_data->'schedule';select * into strict c from aqarak_internal.re_contracts x where x.id=out_id for update;
  if c.archived_at is not null or jsonb_typeof(sch) is distinct from 'array' or jsonb_array_length(sch) not between 1 and 120 or exists(select 1 from aqarak_internal.re_collection t join aqarak_internal.re_installments i on i.id=t.installment_id where i.contract_id=out_id) then raise exception 'Only unpaid non-archived contracts can be rescheduled';end if;
  total:=0;for row in select x from jsonb_array_elements(sch) x loop
   amount:=(row->>'amount')::numeric;
   if amount is null or amount<=0 or amount<>round(amount,3) or row->>'due_date' is null or (row->>'due_date')::date<c.start_date or (c.end_date is not null and (row->>'due_date')::date>c.end_date) or (row->>'due_date')::date>c.start_date+interval '30 years' then raise exception 'Invalid installment';end if;
   total:=total+amount;
  end loop;
  if total<>c.total then raise exception 'Schedule must equal contract total';end if;
  if c.down_payment>0 and ((sch->0->>'amount')::numeric<>c.down_payment or (sch->0->>'due_date')::date<>c.start_date) then raise exception 'Keep the contractual down payment';end if;
  select coalesce(jsonb_agg(to_jsonb(i) order by i.sequence_no),'[]') into old from aqarak_internal.re_installments i where i.contract_id=out_id;
  delete from aqarak_internal.re_installments i where i.contract_id=out_id;
  seq:=case when c.down_payment>0 then 0 else 1 end;for row in select x from jsonb_array_elements(sch) x loop
   insert into aqarak_internal.re_installments(contract_id,sequence_no,due_date,amount) values(out_id,seq,(row->>'due_date')::date,(row->>'amount')::numeric);seq:=seq+1;
  end loop;
 else raise exception 'Invalid action';
 end case;
 insert into aqarak_internal.re_changes(actor_id,event,entity_id,before_data,after_data) values(uid,p_action,out_id,old,case when p_action='document_upload' then p_data-'base64' else p_data end);
 return jsonb_build_object('id',out_id,'replayed',false);
end; $$;
create function public.aqarak_workspace_document(p_id bigint) returns jsonb
language plpgsql security definer set search_path='' as $$
declare ctx jsonb:=aqarak_internal.ws_context();p jsonb:=ctx->'payload';a jsonb:=ctx->'actor';r text:=a->>'role';doc aqarak_internal.re_documents%rowtype;d jsonb;
begin
 select * into strict doc from aqarak_internal.re_documents where id=p_id;
 if doc.project_id is not null then
  if r not in ('manager','employee','customer') then raise exception 'Not authorized' using errcode='42501';end if;
 else
  select x into d from aqarak_internal.re_contracts c join lateral jsonb_array_elements(p->'deals') x on (x->>'id')::bigint=c.deal_id where c.id=doc.contract_id;
  if not aqarak_internal.ws_deal_visible(p,a,d) then raise exception 'Not authorized' using errcode='42501';end if;
 end if;
 return jsonb_build_object('filename',doc.filename,'media_type',doc.media_type,'base64',encode(doc.blob,'base64'));
end; $$;
revoke execute on function public.aqarak_workspace_read(),public.aqarak_workspace_write(text,jsonb),public.aqarak_workspace_document(bigint) from public,anon,authenticated;
grant execute on function public.aqarak_workspace_read(),public.aqarak_workspace_write(text,jsonb),public.aqarak_workspace_document(bigint) to authenticated;
commit;
