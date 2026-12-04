CREATE OR REPLACE FUNCTION aqarak_internal.commit_v5(p_expected_revision bigint, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s aqarak_internal.demo_state%rowtype; a jsonb; r text; u text; q jsonb; k text; x jsonb; d jsonb; prop jsonb; staff jsonb; oldp jsonb; nr bigint; received numeric; paid numeric; eligible numeric; rate numeric; comm numeric; act text; result jsonb; projected jsonb; request_id bigint; incoming jsonb; audit_row jsonb; 
begin
 select * into strict s from aqarak_internal.demo_state where id=1 for update;
 a:=aqarak_internal.actor(s.payload);r:=a->>'role';u:=a->>'username';
 if p_expected_revision is distinct from s.revision then return jsonb_build_object('conflict',true,'revision',s.revision); end if;
 if jsonb_typeof(p_payload) is distinct from 'object' or octet_length(p_payload::text)>2500000 then raise exception 'invalid payload' using errcode='22023'; end if;
 q:=p_payload;
 if r='customer' then
  q:=s.payload;
  if jsonb_typeof(p_payload->'favorites') is distinct from 'array' or jsonb_typeof(p_payload->'requests') is distinct from 'array' then raise exception 'invalid customer payload' using errcode='22023'; end if;
  -- Customer may modify only their own favorites and append genuine requests.
  if exists(select 1 from jsonb_array_elements(p_payload->'favorites') f where f->>'username' is distinct from u) or exists(select 1 from jsonb_array_elements(p_payload->'requests') f where f->>'username' is distinct from u) then raise exception 'cross-customer write' using errcode='42501'; end if;
  if exists(select 1 from jsonb_array_elements(p_payload->'favorites') f where not exists(select 1 from jsonb_array_elements(s.payload->'properties') z where z->'id'=f->'property_id' and z->>'status'='available') and not exists(select 1 from jsonb_array_elements(s.payload->'favorites') z where z->>'username'=u and z->'property_id'=f->'property_id')) then raise exception 'unavailable favorite' using errcode='22023'; end if;
  q:=jsonb_set(q,'{favorites}',(select coalesce(jsonb_agg(f),'[]') from jsonb_array_elements(s.payload->'favorites') f where f->>'username'<>u)||(select coalesce(jsonb_agg(distinct jsonb_build_object('username',u,'property_id',f->'property_id')),'[]') from jsonb_array_elements(p_payload->'favorites') f));
  select coalesce(max((f->>'id')::bigint),0) into request_id from jsonb_array_elements(s.payload->'requests') f;
  for x in select f from jsonb_array_elements(p_payload->'requests') f loop
   if exists(select 1 from jsonb_array_elements(s.payload->'requests') z where z->>'username'=u and z->'property_id'=x->'property_id' and z->>'kind'=x->>'kind' and z->>'date'=x->>'date') then continue; end if;
   if x->>'status' is distinct from 'جديد' or x->>'kind' not in ('معاينة','شراء','إيجار') then raise exception 'invalid customer request' using errcode='22023'; end if;
   select z into prop from jsonb_array_elements(s.payload->'properties') z where z->'id'=x->'property_id' and z->>'status'='available';
   if prop is null then raise exception 'property not available' using errcode='22023'; end if;
   if exists(select 1 from jsonb_array_elements(q->'requests') z where z->>'username'=u and z->'property_id'=x->'property_id' and z->>'kind'=x->>'kind' and z->>'status'='جديد') then continue; end if;
   request_id:=request_id+1;
   q:=jsonb_set(q,'{requests}',(q->'requests')||jsonb_build_array(jsonb_build_object('id',request_id,'username',u,'property_id',prop->'id','title',prop->>'title','kind',x->>'kind','date',(now() at time zone 'Asia/Amman')::date,'status','جديد')));
  end loop;
 else
  -- Existing identities may only be changed by admin toggling active; account creation requires Auth trigger.
  if jsonb_typeof(q->'accounts') is distinct from 'array' or jsonb_array_length(q->'accounts')<>jsonb_array_length(s.payload->'accounts') or exists(select 1 from jsonb_array_elements(q->'accounts') n where not exists(select 1 from jsonb_array_elements(s.payload->'accounts') o where o->'id'=n->'id' and (case when r='admin' and o->>'role'<>'admin' then o-'active'=n-'active' else o=n end))) then raise exception 'account mutation denied' using errcode='42501'; end if;
  -- Operational records: no silent deletion or reassignment of identities.
  foreach k in array array['areas','owners','customers','history'] loop
   if jsonb_typeof(q->k) is distinct from 'array' or exists(select 1 from jsonb_array_elements(s.payload->k) o where not exists(select 1 from jsonb_array_elements(q->k) n where n=o)) then raise exception 'existing record is immutable: %',k using errcode='42501'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(q->'customers') n where not exists(select 1 from jsonb_array_elements(s.payload->'customers') o where n->'id'=o->'id') and (n?'account' or length(trim(coalesce(n->>'name','')))<1 or length(trim(coalesce(n->>'phone','')))<1)) then raise exception 'invalid customer record' using errcode='22023'; end if;
  if exists(select 1 from jsonb_array_elements(s.payload->'properties') o where not exists(select 1 from jsonb_array_elements(q->'properties') n where n->'id'=o->'id' and (n-'title'-'size'-'rooms'-'details'-'price'-'status'-'owner'-'area')=(o-'title'-'size'-'rooms'-'details'-'price'-'status'-'owner'-'area') and (o->>'status' not in ('sold','rented') or n=o))) then raise exception 'property deletion, reassignment or closed property edit denied' using errcode='42501'; end if;
  for x in select n from jsonb_array_elements(q->'properties') n where not exists(select 1 from jsonb_array_elements(s.payload->'properties') o where n=o) loop
   if x->>'status' not in ('available','reserved','archived','sold','rented') or x->>'offer' not in ('sale','rent') or length(trim(coalesce(x->>'title','')))<1 or jsonb_typeof(x->'price') is distinct from 'number' or (x->>'price')::numeric<=0 or jsonb_typeof(x->'size') is distinct from 'number' or (x->>'size')::numeric<=0 or jsonb_typeof(x->'rooms') is distinct from 'number' or (x->>'rooms')::numeric<0 or trunc((x->>'rooms')::numeric)<>(x->>'rooms')::numeric then raise exception 'invalid property' using errcode='22023'; end if;
   select z into oldp from jsonb_array_elements(s.payload->'properties') z where z->'id'=x->'id';
   if oldp is null and x->>'status'<>'available' then raise exception 'new property must be available' using errcode='22023'; end if;
   if x->>'status' in ('sold','rented') and oldp->>'status' is distinct from x->>'status' and not exists(select 1 from jsonb_array_elements(q->'deals') newdeal where newdeal->'property_id'=x->'id' and not exists(select 1 from jsonb_array_elements(s.payload->'deals') o where o->'id'=newdeal->'id')) then raise exception 'property closing requires a deal' using errcode='22023'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(s.payload->'appointments') o where not exists(select 1 from jsonb_array_elements(q->'appointments') n where n->'id'=o->'id' and n-'status'-'title'-'customer'=o-'status'-'title'-'customer' and (n->>'status'=o->>'status' or (o->>'status'='scheduled' and n->>'status' in ('completed','cancelled'))))) then raise exception 'invalid appointment transition' using errcode='42501'; end if;
  for x in select n from jsonb_array_elements(q->'appointments') n where not exists(select 1 from jsonb_array_elements(s.payload->'appointments') o where o->'id'=n->'id') loop
   if x->>'status' is distinct from 'scheduled' or not exists(select 1 from jsonb_array_elements(q->'properties') z where z->'id'=x->'property_id' and z->>'status' in ('available','reserved')) or not exists(select 1 from jsonb_array_elements(q->'customers') z where z->'id'=x->'customer_id') or x->>'date' is null or ((x->>'date')::timestamp at time zone 'Asia/Amman')<=now() then raise exception 'invalid appointment' using errcode='22023'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(s.payload->'requests') o where not exists(select 1 from jsonb_array_elements(q->'requests') n where n->'id'=o->'id' and n-'status'=o-'status' and (n->>'status'=o->>'status' or (o->>'status'='جديد' and n->>'status'='تمت المتابعة')))) or jsonb_array_length(q->'requests')<>jsonb_array_length(s.payload->'requests') then raise exception 'invalid customer request transition' using errcode='42501'; end if;
  -- Existing financial records are immutable; financial corrections require a separate audited reversal workflow.
  foreach k in array array['deals','payments','payouts','expenses'] loop
   if jsonb_typeof(q->k) is distinct from 'array' or exists(select 1 from jsonb_array_elements(s.payload->k) o where not exists(select 1 from jsonb_array_elements(q->k) n where n->'id'=o->'id' and (case when k='deals' then n-'title'-'customer'=o-'title'-'customer' else n=o end))) then raise exception 'financial history is immutable: %',k using errcode='42501'; end if;
  end loop;
  -- Validate new deals and ensure a property can be closed only once.
  for x in select n from jsonb_array_elements(q->'deals') n where not exists(select 1 from jsonb_array_elements(s.payload->'deals') o where o->'id'=n->'id') loop
   if r not in ('manager','employee') then raise exception 'deal creation denied' using errcode='42501'; end if;
   select z into prop from jsonb_array_elements(q->'properties') z where z->'id'=x->'property_id';
   select z into oldp from jsonb_array_elements(s.payload->'properties') z where z->'id'=x->'property_id';
   select z into staff from jsonb_array_elements(s.payload->'accounts') z where z->'id'=x->'employee_id';
   if prop is null or oldp is null or oldp->>'status' not in ('available','reserved') or prop->>'offer' is distinct from x->>'kind' or prop->>'status' is distinct from (case x->>'kind' when 'sale' then 'sold' when 'rent' then 'rented' end) or staff is null or staff->>'active' is distinct from 'true' or staff->>'role' not in ('employee','manager') or (r='employee' and staff->'id' is distinct from a->'id') then raise exception 'invalid deal linkage' using errcode='22023'; end if;
   if jsonb_typeof(x->'amount') is distinct from 'number' or (x->>'amount')::numeric<=0 or (x->>'amount')::numeric>1e12 or x->>'kind' not in ('sale','rent') then raise exception 'invalid deal amount' using errcode='22023'; end if;
   comm:=round((x->>'amount')::numeric*case x->>'kind' when 'sale' then .02 else .5 end,2);
   rate:=case staff->>'role' when 'employee' then (s.payload->>'employeeRate')::numeric else 0 end;
   if (x->>'commission')::numeric is distinct from comm or (x->>'employee_rate')::numeric is distinct from rate or (x->>'employee_commission')::numeric is distinct from round(comm*rate,2) or (x->>'office_commission')::numeric is distinct from comm-round(comm*rate,2) or (x->>'office_rate')::numeric is distinct from round(1-rate,2) then raise exception 'invalid commission calculation' using errcode='22023'; end if;
   if x->>'kind'='rent' and (x->>'end_date' is null or (x->>'end_date')::date<=(now() at time zone 'Asia/Amman')::date) then raise exception 'invalid rental end date' using errcode='22023'; end if;
   if (select count(*) from jsonb_array_elements(q->'deals') z where z->'property_id'=x->'property_id' and not exists(select 1 from jsonb_array_elements(s.payload->'deals') o where o->'id'=z->'id'))<>1 then raise exception 'duplicate deal' using errcode='23505'; end if;
  end loop;
  for x in select n from jsonb_array_elements(q->'payments') n where not exists(select 1 from jsonb_array_elements(s.payload->'payments') o where o->'id'=n->'id') loop
   if r not in ('manager','accountant') then raise exception 'payment creation denied' using errcode='42501'; end if;
   select z into d from jsonb_array_elements(q->'deals') z where z->'id'=x->'deal_id';
   if d is null or jsonb_typeof(x->'amount') is distinct from 'number' or (x->>'amount')::numeric<=0 then raise exception 'invalid payment' using errcode='22023'; end if;
   select coalesce(sum((z->>'amount')::numeric),0) into received from jsonb_array_elements(q->'payments') z where z->'deal_id'=d->'id';
   if received>(d->>'commission')::numeric then raise exception 'payment exceeds commission' using errcode='22023'; end if;
  end loop;
  for x in select n from jsonb_array_elements(q->'payouts') n where not exists(select 1 from jsonb_array_elements(s.payload->'payouts') o where o->'id'=n->'id') loop
   if r<>'accountant' then raise exception 'payout creation denied' using errcode='42501'; end if;
   select z into d from jsonb_array_elements(q->'deals') z where z->'id'=x->'deal_id';
   if d is null or x->'employee_id' is distinct from d->'employee_id' or x->'created_by' is distinct from a->'id' or jsonb_typeof(x->'amount') is distinct from 'number' or (x->>'amount')::numeric<=0 then raise exception 'invalid payout' using errcode='22023'; end if;
   select coalesce(sum((z->>'amount')::numeric),0) into received from jsonb_array_elements(q->'payments') z where z->'deal_id'=d->'id';
   select coalesce(sum((z->>'amount')::numeric),0) into paid from jsonb_array_elements(q->'payouts') z where z->'deal_id'=d->'id';
   eligible:=case when (d->>'commission')::numeric>0 then least((d->>'employee_commission')::numeric,round(received*(d->>'employee_commission')::numeric/(d->>'commission')::numeric,2)) else 0 end;
   if paid>eligible then raise exception 'payout exceeds collected employee share' using errcode='22023'; end if;
  end loop;
  for x in select n from jsonb_array_elements(q->'expenses') n where not exists(select 1 from jsonb_array_elements(s.payload->'expenses') o where o->'id'=n->'id') loop
   if r not in ('manager','accountant') or jsonb_typeof(x->'amount') is distinct from 'number' or (x->>'amount')::numeric<=0 or (x->>'amount')::numeric>1e9 or length(trim(coalesce(x->>'name',''))) not between 1 and 500 then raise exception 'invalid expense' using errcode='22023'; end if;
  end loop;
 end if;
 -- Audit is server-generated; never trust supplied event author or delete history.
 q:=jsonb_set(q,'{audit}',s.payload->'audit');
 select coalesce(max((z->>'id')::bigint),0) into nr from jsonb_array_elements(s.payload->'audit') z;
 foreach k in array array['properties','areas','owners','customers','deals','payments','appointments','accounts','favorites','requests','history','payouts','expenses','crm','documents','goals','campaigns','notices','employeeRate'] loop
  if q->k is distinct from s.payload->k then
   nr:=nr+1;act:=case k when 'accounts' then 'account_toggle' when 'deals' then 'deal' when 'payments' then 'payment' when 'payouts' then 'employee_payout' when 'expenses' then 'expense' else 'server_'||k end;
   q:=jsonb_set(q,'{audit}',jsonb_build_array(jsonb_build_object('id',nr,'user_id',a->'id','action',act,'date',clock_timestamp()))||(q->'audit'));
  end if;
 end loop;
 -- The original core validator retains collection authorization, shape and references.
 result:=aqarak_internal.commit_legacy_checked(p_expected_revision,q);
 if coalesce((result->>'conflict')::boolean,false) then return result; end if;
 return result||jsonb_build_object('payload',case when r='customer' then aqarak_internal.customer_projection(q,u) else q end);
end;$function$
;

-- V5 phase 2: role-scoped views, server-side merge of only permitted collections,
-- canonical state returned after each commit. All records remain in the same database.
create or replace function aqarak_internal.scope_v5(p jsonb,a jsonb) returns jsonb
language plpgsql stable set search_path='' as $$
declare r text:=a->>'role'; u text:=a->>'username'; k text; q jsonb; ds jsonb; ps jsonb; counts jsonb:='{}'; maxid bigint; issues jsonb:='[]';
begin
 if r='customer' then q:=aqarak_internal.customer_projection(p,u);
 elsif r='manager' then q:=p;
 else
  q:=jsonb_build_object('marketVersion',p->'marketVersion','peopleVersion',p->'peopleVersion','employeeRate',0);
  foreach k in array array['properties','areas','owners','customers','deals','payments','appointments','audit','accounts','favorites','requests','history','payouts','expenses','crm','documents','goals','campaigns','notices'] loop q:=jsonb_set(q,array[k],'[]'); end loop;
  if r='employee' then
   foreach k in array array['properties','areas','owners','customers','appointments','requests','history','crm','documents','campaigns','notices','employeeRate'] loop q:=jsonb_set(q,array[k],p->k); end loop;
   select coalesce(jsonb_agg(x),'[]') into ds from jsonb_array_elements(p->'deals') x where x->'employee_id'=a->'id';
   q:=q||jsonb_build_object('deals',ds,'accounts',jsonb_build_array(a),
    'payments',(select coalesce(jsonb_agg(x),'[]') from jsonb_array_elements(p->'payments') x where exists(select 1 from jsonb_array_elements(ds) d where d->'id'=x->'deal_id')),
    'payouts',(select coalesce(jsonb_agg(x),'[]') from jsonb_array_elements(p->'payouts') x where x->'employee_id'=a->'id'));
  elsif r='accountant' then
   ds:=p->'deals';
   select coalesce(jsonb_agg(x),'[]') into ps from jsonb_array_elements(p->'properties') x where exists(select 1 from jsonb_array_elements(ds) d where d->'property_id'=x->'id');
   q:=q||jsonb_build_object('deals',ds,'payments',p->'payments','payouts',p->'payouts','expenses',p->'expenses','properties',ps,'areas',p->'areas',
    'customers',(select coalesce(jsonb_agg(x-'account'-'budget'-'area'-'offer'-'office_id'),'[]') from jsonb_array_elements(p->'customers') x where exists(select 1 from jsonb_array_elements(ds) d where d->'customer_id'=x->'id')),
    'owners',(select coalesce(jsonb_agg(x-'phone'),'[]') from jsonb_array_elements(p->'owners') x where exists(select 1 from jsonb_array_elements(ps) z where z->'owner_id'=x->'id')),
    'accounts',(select coalesce(jsonb_agg(x),'[]') from jsonb_array_elements(p->'accounts') x where x->'id'=a->'id' or x->>'role' in ('employee','manager')));
  elsif r='admin' then
   q:=q||jsonb_build_object('accounts',p->'accounts','areas',p->'areas',
    'properties',(select coalesce(jsonb_agg(x-'owner'-'owner_id'-'office_id'),'[]') from jsonb_array_elements(p->'properties') x),
    'audit',(select coalesce(jsonb_agg(x),'[]') from jsonb_array_elements(p->'audit') x where x->>'action' in ('etl','account_create','account_toggle','backup')));
   select coalesce(jsonb_agg(msg),'[]') into issues from (
    select 'علاقة عقار مفقودة'::text msg from jsonb_array_elements(p->'properties') z where not exists(select 1 from jsonb_array_elements(p->'owners') o where o->'id'=z->'owner_id') or not exists(select 1 from jsonb_array_elements(p->'areas') o where o->'id'=z->'area_id')
    union all select 'علاقة صفقة مفقودة' from jsonb_array_elements(p->'deals') z where not exists(select 1 from jsonb_array_elements(p->'properties') o where o->'id'=z->'property_id') or not exists(select 1 from jsonb_array_elements(p->'customers') o where o->'id'=z->'customer_id') or not exists(select 1 from jsonb_array_elements(p->'accounts') o where o->'id'=z->'employee_id')
    union all select 'دفعة غير صالحة' from jsonb_array_elements(p->'payments') z where not exists(select 1 from jsonb_array_elements(p->'deals') o where o->'id'=z->'deal_id') or (z->>'amount')::numeric<=0
    union all select 'تجاوز العمولة' from jsonb_array_elements(p->'deals') d where (select coalesce(sum((z->>'amount')::numeric),0) from jsonb_array_elements(p->'payments') z where z->'deal_id'=d->'id')>(d->>'commission')::numeric
   ) checks;
   q:=q||jsonb_build_object('_integrity',issues);
  else raise exception 'unknown role' using errcode='42501';
  end if;
 end if;
 q:=jsonb_set(q,'{accounts}',(select coalesce(jsonb_agg(x-'password'),'[]') from jsonb_array_elements(q->'accounts') x));
 -- ID allocation across hidden records; no names or hidden record payload exposed.
 if r in ('manager','employee','accountant','admin') then
  foreach k in array array['properties','areas','owners','customers','deals','payments','appointments','audit','accounts','requests','history','payouts','expenses','crm','documents','goals','campaigns','notices'] loop
   select coalesce(max((x->>'id')::bigint),0) into maxid from jsonb_array_elements(p->k) x;
   counts:=counts||jsonb_build_object(k,maxid);
  end loop;
 end if;
 return q||jsonb_build_object('_scope',r,'_nextIds',counts);
end;$$;
revoke all on function aqarak_internal.scope_v5(jsonb,jsonb) from public,anon,authenticated;
alter function aqarak_internal.commit_v5(bigint,jsonb) rename to commit_full_v5;
revoke all on function aqarak_internal.commit_full_v5(bigint,jsonb) from public,anon,authenticated;
create or replace function aqarak_internal.read_v5(p_revision bigint) returns jsonb
language plpgsql security definer set search_path='' as $$
declare s aqarak_internal.demo_state%rowtype; a jsonb;
begin
 select * into strict s from aqarak_internal.demo_state where id=1;
 a:=aqarak_internal.actor(s.payload);
 return jsonb_build_object('revision',s.revision,'updated_at',s.updated_at,'payload',case when s.revision=p_revision then null else aqarak_internal.scope_v5(s.payload,a) end);
end;$$;
create or replace function aqarak_internal.commit_v5(p_expected_revision bigint,p_payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare s aqarak_internal.demo_state%rowtype; a jsonb; r text; q jsonb; k text; ks text[]; x jsonb; original jsonb; result jsonb; maxid bigint;
begin
 select * into strict s from aqarak_internal.demo_state where id=1 for update;
 a:=aqarak_internal.actor(s.payload); r:=a->>'role';
 if p_expected_revision is distinct from s.revision then return jsonb_build_object('conflict',true,'revision',s.revision); end if;
 if jsonb_typeof(p_payload) is distinct from 'object' or octet_length(p_payload::text)>2500000 then raise exception 'invalid payload' using errcode='22023'; end if;
 if r='customer' then result:=aqarak_internal.commit_full_v5(p_expected_revision,p_payload);
 else
  q:=s.payload;
  ks:=case r when 'manager' then array['properties','areas','owners','customers','deals','payments','appointments','requests','history','expenses','crm','documents','goals','campaigns','notices','employeeRate'] when 'employee' then array['properties','areas','owners','customers','deals','appointments','requests','history','crm','documents','campaigns','notices'] when 'accountant' then array['payments','payouts','expenses'] when 'admin' then array[]::text[] else array[]::text[] end;
  foreach k in array ks loop
   if k='employeeRate' then q:=jsonb_set(q,array[k],p_payload->k);continue; end if;
   if jsonb_typeof(p_payload->k) is distinct from 'array' then raise exception 'missing collection %',k using errcode='22023'; end if;
   if r='employee' and k='deals' then
    if exists(select 1 from jsonb_array_elements(p_payload->k) z where z->'employee_id' is distinct from a->'id') then raise exception 'employee deal scope denied' using errcode='42501'; end if;
    q:=jsonb_set(q,array[k],(select coalesce(jsonb_agg(z),'[]') from jsonb_array_elements(s.payload->k) z where z->'employee_id' is distinct from a->'id')||(p_payload->k));
   else q:=jsonb_set(q,array[k],p_payload->k);end if;
  end loop;
  if r='admin' then
   if jsonb_typeof(p_payload->'accounts') is distinct from 'array' or jsonb_array_length(p_payload->'accounts')<>jsonb_array_length(s.payload->'accounts') then raise exception 'account scope mismatch' using errcode='42501'; end if;
   for x in select z from jsonb_array_elements(p_payload->'accounts') z loop
    select z into original from jsonb_array_elements(s.payload->'accounts') z where z->'id'=x->'id';
    if original is null or original-'password'-'active' is distinct from x-'password'-'active' or jsonb_typeof(x->'active') is distinct from 'boolean' or (original->>'role'='admin' and original->'active' is distinct from x->'active') then raise exception 'invalid account change' using errcode='42501'; end if;
   end loop;
   q:=jsonb_set(q,'{accounts}',(select jsonb_agg(jsonb_set(o,'{active}',n->'active') order by ord) from jsonb_array_elements(s.payload->'accounts') with ordinality z(o,ord) join lateral (select x as n from jsonb_array_elements(p_payload->'accounts') x where x->'id'=o->'id') t on true));
  end if;
  -- Ignore supplied read-only collections rather than letting a scoped snapshot erase hidden rows.
  result:=aqarak_internal.commit_full_v5(p_expected_revision,q);
 end if;
 if coalesce((result->>'conflict')::boolean,false) then return result; end if;
 select * into strict s from aqarak_internal.demo_state where id=1;
 return (result-'payload')||jsonb_build_object('payload',aqarak_internal.scope_v5(s.payload,a));
end;$$;
revoke all on function aqarak_internal.commit_v5(bigint,jsonb) from public,anon,authenticated;
grant execute on function aqarak_internal.commit_v5(bigint,jsonb) to authenticated;
create or replace function public.aqarak_demo_commit(p_expected_revision bigint,p_payload jsonb) returns jsonb
language sql security invoker set search_path='' as $$select aqarak_internal.commit_v5(p_expected_revision,p_payload)$$;

-- Full customer -> employee -> accountant -> manager workflow, isolated in a rolled-back subtransaction.
do $qa$
declare original jsonb; origrev bigint; u record; a jsonb; q jsonb; rr jsonb; prop jsonb; c jsonb; d jsonb; v bigint; did bigint; cid bigint; pid bigint; rid bigint; aid bigint; amount numeric; commission numeric; share numeric; own text; n int; 
begin
 select payload,revision into strict original,origrev from aqarak_internal.demo_state where id=1;
 for u in select id,raw_app_meta_data m from auth.users where raw_app_meta_data->>'aqarak_demo'='true' loop
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u.id,'role','authenticated','app_metadata',u.m)::text,true);
  q:=public.aqarak_demo_read(-1)->'payload'; 
  if q->>'_scope' is distinct from u.m->>'aqarak_role' or exists(select 1 from jsonb_array_elements(q->'accounts') x where x?'password') then raise exception 'identity or password scope failure'; end if;
  if u.m->>'aqarak_role'='employee' and (jsonb_array_length(q->'accounts')<>1 or jsonb_array_length(q->'expenses')<>0 or jsonb_array_length(q->'goals')<>0 or exists(select 1 from jsonb_array_elements(q->'deals') x where x->'employee_id' is distinct from q->'accounts'->0->'id')) then raise exception 'employee scope failure'; end if;
  if u.m->>'aqarak_role'='accountant' and (jsonb_array_length(q->'appointments')<>0 or jsonb_array_length(q->'crm')<>0 or jsonb_array_length(q->'requests')<>0 or jsonb_array_length(q->'documents')<>0 or exists(select 1 from jsonb_array_elements(q->'owners') x where x?'phone')) then raise exception 'accountant scope failure'; end if;
  if u.m->>'aqarak_role'='admin' and (jsonb_array_length(q->'deals')<>0 or jsonb_array_length(q->'customers')<>0 or jsonb_array_length(q->'payments')<>0 or jsonb_array_length(q->'owners')<>0 or exists(select 1 from jsonb_array_elements(q->'properties') x where x?'owner_id')) then raise exception 'admin scope failure'; end if;
 end loop;
 begin
  select id,raw_app_meta_data m into strict u from auth.users where raw_app_meta_data->>'aqarak_username'='customer';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u.id,'role','authenticated','app_metadata',u.m)::text,true);
  rr:=public.aqarak_demo_read(-1); q:=rr->'payload';v:=(rr->>'revision')::bigint;own:=u.m->>'aqarak_username';
  select x into strict prop from jsonb_array_elements(q->'properties') x where x->>'status'='available' and x->>'offer'='sale' limit 1;
  pid:=(prop->>'id')::bigint;
  select x into strict c from jsonb_array_elements(q->'customers') x where x->>'account'=own limit 1;
  cid:=(c->>'id')::bigint;
  q:=jsonb_set(q,'{requests}',(q->'requests')||jsonb_build_array(jsonb_build_object('id',9000001,'username',own,'property_id',pid,'title',prop->>'title','kind','معاينة','date',(now() at time zone 'Asia/Amman')::date,'status','جديد')));
  rr:=public.aqarak_demo_commit(v,q);if rr->>'conflict'<>'false' then raise exception 'request commit conflict';end if;
  v:=(rr->>'revision')::bigint;
  select (x->>'id')::bigint into strict rid from jsonb_array_elements(rr->'payload'->'requests') x where x->>'username'=own and (x->>'property_id')::bigint=pid and x->>'status'='جديد' limit 1;
  select id,raw_app_meta_data m into strict u from auth.users where raw_app_meta_data->>'aqarak_username'='employee';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u.id,'role','authenticated','app_metadata',u.m)::text,true);
  q:=public.aqarak_demo_read(-1)->'payload';a:=q->'accounts'->0;
  if not exists(select 1 from jsonb_array_elements(q->'requests') x where (x->>'id')::bigint=rid) then raise exception 'customer request not received by employee'; end if;
  q:=jsonb_set(q,'{requests}',(select jsonb_agg(case when (x->>'id')::bigint=rid then jsonb_set(x,'{status}','"تمت المتابعة"') else x end) from jsonb_array_elements(q->'requests') x));
  aid:=(q->'_nextIds'->>'appointments')::bigint+1;
  q:=jsonb_set(q,'{appointments}',(q->'appointments')||jsonb_build_array(jsonb_build_object('id',aid,'property_id',pid,'customer_id',cid,'title',prop->>'title','customer',c->>'name','date',to_char((now() at time zone 'Asia/Amman')+interval '1 day','YYYY-MM-DD"T"HH24:MI'),'status','scheduled')));
  rr:=public.aqarak_demo_commit(v,q);if rr->>'conflict'<>'false' then raise exception 'appointment commit conflict';end if;
  v:=(rr->>'revision')::bigint;q:=rr->'payload';
  q:=jsonb_set(q,'{appointments}',(select jsonb_agg(case when (x->>'id')::bigint=aid then jsonb_set(x,'{status}','"completed"') else x end) from jsonb_array_elements(q->'appointments') x));
  rr:=public.aqarak_demo_commit(v,q);v:=(rr->>'revision')::bigint;q:=rr->'payload';
  did:=(q->'_nextIds'->>'deals')::bigint+1;amount:=100000;commission:=2000;share:=(q->>'employeeRate')::numeric;
  d:=jsonb_build_object('id',did,'property_id',pid,'customer_id',cid,'title',prop->>'title','customer',c->>'name','kind','sale','amount',amount,'commission',commission,'commission_rate',.02,'employee_rate',share,'office_rate',round(1-share,2),'employee_commission',round(commission*share,2),'office_commission',commission-round(commission*share,2),'employee_id',a->'id','date',(now() at time zone 'Asia/Amman')::date,'end_date',null);
  q:=jsonb_set(q,'{deals}',(q->'deals')||jsonb_build_array(d));
  q:=jsonb_set(q,'{properties}',(select jsonb_agg(case when (x->>'id')::bigint=pid then jsonb_set(x,'{status}','"sold"') else x end) from jsonb_array_elements(q->'properties') x));
  rr:=public.aqarak_demo_commit(v,q);if rr->>'conflict'<>'false' then raise exception 'deal commit conflict';end if;v:=(rr->>'revision')::bigint;
  select id,raw_app_meta_data m into strict u from auth.users where raw_app_meta_data->>'aqarak_username'='accountant';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u.id,'role','authenticated','app_metadata',u.m)::text,true);
  q:=public.aqarak_demo_read(-1)->'payload'; select x into strict a from jsonb_array_elements(q->'accounts') x where x->>'role'='accountant';
  if not exists(select 1 from jsonb_array_elements(q->'deals') x where (x->>'id')::bigint=did) then raise exception 'accountant cannot see new deal';end if;
  q:=jsonb_set(q,'{payments}',(q->'payments')||jsonb_build_array(jsonb_build_object('id',(q->'_nextIds'->>'payments')::bigint+1,'deal_id',did,'amount',commission,'date',(now() at time zone 'Asia/Amman')::date)));
  rr:=public.aqarak_demo_commit(v,q);if rr->>'conflict'<>'false' then raise exception 'payment commit conflict';end if;v:=(rr->>'revision')::bigint;q:=rr->'payload';
  if share>0 then
   q:=jsonb_set(q,'{payouts}',(q->'payouts')||jsonb_build_array(jsonb_build_object('id',(q->'_nextIds'->>'payouts')::bigint+1,'deal_id',did,'employee_id',d->'employee_id','created_by',a->'id','amount',round(commission*share,2),'date',(now() at time zone 'Asia/Amman')::date)));
   rr:=public.aqarak_demo_commit(v,q);if rr->>'conflict'<>'false' then raise exception 'payout commit conflict';end if;
  end if;
  select id,raw_app_meta_data m into strict u from auth.users where raw_app_meta_data->>'aqarak_username'='manager';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u.id,'role','authenticated','app_metadata',u.m)::text,true);
  q:=public.aqarak_demo_read(-1)->'payload';
  if not exists(select 1 from jsonb_array_elements(q->'deals') x where (x->>'id')::bigint=did) or not exists(select 1 from jsonb_array_elements(q->'payments') x where (x->>'deal_id')::bigint=did) or not exists(select 1 from jsonb_array_elements(q->'properties') x where (x->>'id')::bigint=pid and x->>'status'='sold') then raise exception 'manager flow missing';end if;
  select id,raw_app_meta_data m into strict u from auth.users where raw_app_meta_data->>'aqarak_username'='customer';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u.id,'role','authenticated','app_metadata',u.m)::text,true);
  q:=public.aqarak_demo_read(-1)->'payload'; if not exists(select 1 from jsonb_array_elements(q->'deals') x where (x->>'id')::bigint=did) or not exists(select 1 from jsonb_array_elements(q->'payments') x where (x->>'deal_id')::bigint=did) then raise exception 'customer own deal/payment missing';end if;
  raise exception using errcode='P9001',message='successful workflow rollback';
 exception when sqlstate 'P9001' then null;end;
 if (select payload from aqarak_internal.demo_state where id=1) is distinct from original or (select revision from aqarak_internal.demo_state where id=1)<>origrev then raise exception 'QA mutation escaped rollback';end if;
 perform set_config('request.jwt.claims','{}',true);
end;$qa$;

-- All existing data remains untouched; only bump revision to invalidate client snapshots.
update aqarak_internal.demo_state set revision=revision+1,updated_at=clock_timestamp() where id=1;
