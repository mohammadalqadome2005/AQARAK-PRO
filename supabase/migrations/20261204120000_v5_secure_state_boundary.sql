
-- V5 phase 1: close raw table access; authorize via live auth identity;
-- customer data projection, immutable financial history, validated new financial records.
CREATE OR REPLACE FUNCTION aqarak_internal.commit_legacy_checked(p_expected_revision bigint, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare s aqarak_internal.demo_state%rowtype; u text; r text; k text; allowed text[]; expected_keys text[]:=array['properties','areas','owners','customers','deals','payments','appointments','audit','accounts','favorites','requests','history','payouts','expenses','crm','documents','goals','campaigns','notices']; n bigint;
begin
 u:=auth.jwt()->'app_metadata'->>'aqarak_username';
 select * into s from aqarak_internal.demo_state where id=1 for update;
 if not found or u is null then raise exception 'unauthorized demo account' using errcode='42501'; end if;
 select a->>'role' into r from jsonb_array_elements(s.payload->'accounts') a where a->>'username'=u and a->>'active'='true';
 if r is null or r<>auth.jwt()->'app_metadata'->>'aqarak_role' then raise exception 'inactive or mismatched demo account' using errcode='42501'; end if;
 if s.revision<>p_expected_revision then return jsonb_build_object('conflict',true,'revision',s.revision); end if;
 if jsonb_typeof(p_payload)<>'object' or octet_length(p_payload::text)>2500000 or p_payload->>'marketVersion'<>'2' or p_payload->>'peopleVersion'<>'1'
 or jsonb_typeof(p_payload->'employeeRate') is distinct from 'number' or (p_payload->>'employeeRate')::numeric not between 0 and .95
 then raise exception 'invalid demo payload' using errcode='22023'; end if;
 foreach k in array expected_keys loop
 if jsonb_typeof(p_payload->k) is distinct from 'array' or jsonb_array_length(p_payload->k)>10000 then raise exception 'invalid collection %',k using errcode='22023'; end if;
 if k<>'favorites' and (select count(*)<>count(distinct x->>'id') or count(*) filter(where jsonb_typeof(x->'id') is distinct from 'number')>0 from jsonb_array_elements(p_payload->k) x)
 then raise exception 'duplicate or missing record ID in %',k using errcode='22023'; end if;
 end loop;
 if jsonb_array_length(p_payload->'accounts')>100 or exists(select 1 from jsonb_array_elements(p_payload->'accounts') a where
 a->>'password' is distinct from 'demo123' or a->>'role' not in ('admin','manager','employee','accountant','customer') or coalesce(a->>'username','') !~ '^[a-z0-9_.@-]{3,80}$' or jsonb_typeof(a->'active') is distinct from 'boolean')
 or (select count(*)<>count(distinct a->>'username') from jsonb_array_elements(p_payload->'accounts') a)
 then raise exception 'only synthetic demo accounts are allowed' using errcode='22023'; end if;
 allowed:=case r when 'admin' then array['accounts','audit']
 when 'manager' then array['properties','areas','owners','customers','deals','payments','appointments','audit','accounts','requests','history','expenses','crm','documents','goals','campaigns','notices','employeeRate']
 when 'employee' then array['properties','areas','owners','customers','deals','appointments','audit','requests','history','crm','documents','campaigns','notices']
 when 'accountant' then array['payments','payouts','expenses','audit','notices']
 when 'customer' then array['favorites','requests','customers','accounts','audit'] else array[]::text[] end;
 foreach k in array (expected_keys||array['employeeRate']) loop
 if not(k=any(allowed)) and (p_payload->k) is distinct from (s.payload->k) then raise exception 'role cannot change collection %',k using errcode='42501'; end if;
 end loop;
 -- Accounts may not be removed or have their identity or role rewritten.
 if exists(select 1 from jsonb_array_elements(s.payload->'accounts') a where not exists(
 select 1 from jsonb_array_elements(p_payload->'accounts') b where b->>'username'=a->>'username'
 and (case when r='admin' and a->>'role'<>'admin' then b-'active'=a-'active' else b=a end)))
 then raise exception 'existing demo identity cannot be rewritten' using errcode='42501'; end if;
 if exists(select 1 from jsonb_array_elements(p_payload->'accounts') a where not exists(select 1 from jsonb_array_elements(s.payload->'accounts') b where b->>'username'=a->>'username')
 and not(case r when 'admin' then a->>'role' in ('manager','employee','accountant') when 'manager' then a->>'role' in ('employee','accountant') when 'customer' then a->>'role'='customer' else false end))
 then raise exception 'role cannot create that account' using errcode='42501'; end if;
 if r='customer' then
  if exists(select 1 from jsonb_array_elements(s.payload->'customers') a where not exists(select 1 from jsonb_array_elements(p_payload->'customers') b where b=a)) then raise exception 'customer cannot rewrite customer records' using errcode='42501'; end if;
  if exists(select 1 from jsonb_array_elements(p_payload->'customers') a where not exists(select 1 from jsonb_array_elements(s.payload->'customers') b where b=a)
   and not exists(select 1 from jsonb_array_elements(p_payload->'accounts') x where x->>'username'=a->>'account' and x->>'role'='customer' and not exists(select 1 from jsonb_array_elements(s.payload->'accounts') y where y->>'username'=x->>'username')))
   then raise exception 'customer registration link required' using errcode='42501'; end if;
  foreach k in array array['favorites','requests'] loop
   if exists(select 1 from jsonb_array_elements(s.payload->k) a where a->>'username' is distinct from u and not exists(select 1 from jsonb_array_elements(p_payload->k) b where a=b))
   or exists(select 1 from jsonb_array_elements(p_payload->k) a where a->>'username' is distinct from u and not exists(select 1 from jsonb_array_elements(s.payload->k) b where a=b))
   then raise exception 'customer cannot modify other customers records' using errcode='42501'; end if;
  end loop;
 end if;
 -- Reject broken relationships for core records.
 if exists(select 1 from jsonb_array_elements(p_payload->'properties') x where not exists(select 1 from jsonb_array_elements(p_payload->'areas') a where a->'id'=x->'area_id') or not exists(select 1 from jsonb_array_elements(p_payload->'owners') a where a->'id'=x->'owner_id'))
 or exists(select 1 from jsonb_array_elements(p_payload->'deals') x where not exists(select 1 from jsonb_array_elements(p_payload->'properties') a where a->'id'=x->'property_id') or not exists(select 1 from jsonb_array_elements(p_payload->'customers') a where a->'id'=x->'customer_id') or not exists(select 1 from jsonb_array_elements(p_payload->'accounts') a where a->'id'=x->'employee_id'))
 or exists(select 1 from jsonb_array_elements(p_payload->'payments') x where not exists(select 1 from jsonb_array_elements(p_payload->'deals') a where a->'id'=x->'deal_id'))
 then raise exception 'missing core reference' using errcode='23503'; end if;
 update aqarak_internal.demo_state set revision=revision+1,payload=p_payload,updated_at=clock_timestamp() where id=1 and revision=p_expected_revision returning revision into n;
 if n is null then return jsonb_build_object('conflict',true); end if;
 return jsonb_build_object('conflict',false,'revision',n);
end;$function$
;
revoke all on function aqarak_internal.commit_legacy_checked(bigint,jsonb) from public,anon,authenticated;
create or replace function aqarak_internal.actor(p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare m jsonb; a jsonb;
begin
 if auth.uid() is null then raise exception 'authentication required' using errcode='42501'; end if;
 select raw_app_meta_data into m from auth.users where id=auth.uid();
 if m->>'aqarak_demo' is distinct from 'true' or m->>'aqarak_username' is distinct from auth.jwt()->'app_metadata'->>'aqarak_username' or m->>'aqarak_role' is distinct from auth.jwt()->'app_metadata'->>'aqarak_role' then raise exception 'identity mismatch' using errcode='42501'; end if;
 select x into a from jsonb_array_elements(p->'accounts') x where x->>'username'=m->>'aqarak_username' and x->>'role'=m->>'aqarak_role' and x->>'active'='true';
 if a is null then raise exception 'inactive account' using errcode='42501'; end if;
 return a;
end;$$;
revoke all on function aqarak_internal.actor(jsonb) from public,anon,authenticated;
create or replace function aqarak_internal.customer_projection(p jsonb,u text) returns jsonb
language plpgsql stable set search_path='' as $$
declare q jsonb:=jsonb_build_object('marketVersion',p->'marketVersion','peopleVersion',p->'peopleVersion','employeeRate',0); k text; cs jsonb; ds jsonb; ps jsonb;
begin
 foreach k in array array['properties','areas','owners','customers','deals','payments','appointments','audit','accounts','favorites','requests','history','payouts','expenses','crm','documents','goals','campaigns','notices'] loop q:=jsonb_set(q,array[k],'[]'::jsonb); end loop;
 select coalesce(jsonb_agg(x),'[]') into cs from jsonb_array_elements(p->'customers') x where x->>'account'=u;
 select coalesce(jsonb_agg(x-'employee_id'-'employee_rate'-'office_rate'-'employee_commission'-'office_commission'),'[]') into ds from jsonb_array_elements(p->'deals') x where exists(select 1 from jsonb_array_elements(cs) c where c->'id'=x->'customer_id');
 select coalesce(jsonb_agg(x-'owner'-'owner_id'-'office_id'),'[]') into ps from jsonb_array_elements(p->'properties') x where x->>'status'='available' or exists(select 1 from jsonb_array_elements(ds) d where d->'property_id'=x->'id');
 q:=q||jsonb_build_object('areas',p->'areas','properties',ps,'customers',cs,'deals',ds,
 'accounts',(select coalesce(jsonb_agg(x-'password'),'[]') from jsonb_array_elements(p->'accounts') x where x->>'username'=u),
 'payments',(select coalesce(jsonb_agg(x),'[]') from jsonb_array_elements(p->'payments') x where exists(select 1 from jsonb_array_elements(ds) d where d->'id'=x->'deal_id')),
 'favorites',(select coalesce(jsonb_agg(x),'[]') from jsonb_array_elements(p->'favorites') x where x->>'username'=u),
 'requests',(select coalesce(jsonb_agg(x),'[]') from jsonb_array_elements(p->'requests') x where x->>'username'=u),
 'documents',(select coalesce(jsonb_agg(x),'[]') from jsonb_array_elements(p->'documents') x where x->>'public'='true' and x->>'type' in ('image/jpeg','image/png','image/webp') and exists(select 1 from jsonb_array_elements(ps) z where z->'id'=x->'property_id' and z->>'status'='available')));
 return q;
end;$$;
revoke all on function aqarak_internal.customer_projection(jsonb,text) from public,anon,authenticated;
create or replace function aqarak_internal.read_v5(p_revision bigint) returns jsonb
language plpgsql security definer set search_path='' as $$
declare s aqarak_internal.demo_state%rowtype; a jsonb; q jsonb;
begin
 select * into strict s from aqarak_internal.demo_state where id=1;
 a:=aqarak_internal.actor(s.payload);
 q:=case when a->>'role'='customer' then aqarak_internal.customer_projection(s.payload,a->>'username') else s.payload end;
 return jsonb_build_object('revision',s.revision,'updated_at',s.updated_at,'payload',case when s.revision=p_revision then null else q end);
end;$$;
revoke all on function aqarak_internal.read_v5(bigint) from public,anon,authenticated;
grant execute on function aqarak_internal.read_v5(bigint) to authenticated;
create or replace function aqarak_internal.commit_v5(p_expected_revision bigint,p_payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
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
   if x->>'status' in ('sold','rented') and oldp->>'status' is distinct from x->>'status' and not exists(select 1 from jsonb_array_elements(q->'deals') d where d->'property_id'=x->'id' and not exists(select 1 from jsonb_array_elements(s.payload->'deals') o where o->'id'=d->'id')) then raise exception 'property closing requires a deal' using errcode='22023'; end if;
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
end;$$;
revoke all on function aqarak_internal.commit_v5(bigint,jsonb) from public,anon,authenticated;
grant execute on function aqarak_internal.commit_v5(bigint,jsonb) to authenticated;
create or replace function public.aqarak_demo_read(p_revision bigint default -1) returns jsonb
language sql security invoker set search_path='' as $$select aqarak_internal.read_v5(p_revision)$$;
create or replace function public.aqarak_demo_commit(p_expected_revision bigint,p_payload jsonb) returns jsonb
language sql security invoker set search_path='' as $$select aqarak_internal.commit_v5(p_expected_revision,p_payload)$$;
revoke all on function public.aqarak_demo_read(bigint),public.aqarak_demo_commit(bigint,jsonb) from public,anon;
grant execute on function public.aqarak_demo_read(bigint),public.aqarak_demo_commit(bigint,jsonb) to authenticated;
revoke all on table aqarak_internal.demo_state from public,anon,authenticated;
-- Transactional live-data checks: accepted test writes are rolled back by subtransaction.
do $test$
declare s aqarak_internal.demo_state%rowtype; us record; a jsonb; q jsonb; rr jsonb; p jsonb; d jsonb; eid bigint; n bigint; denied boolean; before_payload jsonb; 
begin
 select * into strict s from aqarak_internal.demo_state where id=1;
 before_payload:=s.payload;
 if has_table_privilege('authenticated','aqarak_internal.demo_state','SELECT') or has_table_privilege('authenticated','aqarak_internal.demo_state','UPDATE') then raise exception 'raw table still accessible'; end if;
 for us in select id,raw_app_meta_data m from auth.users where raw_app_meta_data->>'aqarak_demo'='true' loop
  perform set_config('request.jwt.claims',jsonb_build_object('sub',us.id,'role','authenticated','app_metadata',us.m)::text,true);
  rr:=public.aqarak_demo_read(-1); if rr->>'revision' is distinct from s.revision::text then raise exception 'read revision mismatch'; end if;
  if us.m->>'aqarak_role'='customer' then
   q:=rr->'payload'; 
   if jsonb_array_length(q->'accounts')<>1 or jsonb_array_length(q->'owners')<>0 or jsonb_array_length(q->'expenses')<>0 or exists(select 1 from jsonb_array_elements(q->'customers') c where c->>'account' is distinct from us.m->>'aqarak_username') or exists(select 1 from jsonb_array_elements(q->'deals') c where c?'employee_commission') then raise exception 'customer scope failure'; end if;
   begin
    perform public.aqarak_demo_commit(s.revision,jsonb_set(q,'{favorites}',jsonb_build_array(jsonb_build_object('username','other_user','property_id',1))));
    raise exception 'cross customer mutation accepted';
   exception when insufficient_privilege then null; end;
   select x into p from jsonb_array_elements(q->'properties') x where x->>'status'='available' limit 1;
   if p is not null then
    begin
     rr:=public.aqarak_demo_commit(s.revision,jsonb_set(q,'{favorites}',(q->'favorites')||jsonb_build_array(jsonb_build_object('username',us.m->>'aqarak_username','property_id',p->'id'))));
     if rr->>'conflict'<>'false' or not exists(select 1 from jsonb_array_elements(rr->'payload'->'favorites') x where x->'property_id'=p->'id') then raise exception 'customer write failure'; end if;
     raise exception using errcode='P9001',message='rollback fixture';
    exception when sqlstate 'P9001' then null; end;
   end if;
  elsif us.m->>'aqarak_role'='accountant' then
   select x into d from jsonb_array_elements(s.payload->'deals') x limit 1;
   select coalesce(max((x->>'id')::bigint),0)+1 into n from jsonb_array_elements(s.payload->'payments') x;
   begin
    perform public.aqarak_demo_commit(s.revision,jsonb_set(s.payload,'{payments}',(s.payload->'payments')||jsonb_build_array(jsonb_build_object('id',n,'deal_id',d->'id','amount',(d->>'commission')::numeric+1,'date',current_date))));
    raise exception 'overpayment accepted';
   exception when invalid_parameter_value then null; end;
   begin
    perform public.aqarak_demo_commit(s.revision,jsonb_set(s.payload,'{payments}','[]'));
    raise exception 'payment deletion accepted';
   exception when insufficient_privilege then null; end;
  end if;
  rr:=public.aqarak_demo_commit(-1,rr->'payload'); if rr->>'conflict'<>'true' then raise exception 'stale revision accepted'; end if;
 end loop;
 if (select payload from aqarak_internal.demo_state where id=1) is distinct from before_payload then raise exception 'fixture escaped rollback'; end if;
 perform set_config('request.jwt.claims','{}',true);
end;$test$;
-- Existing catalog trigger is definer; force all connected browsers to refetch a new revision.
update aqarak_internal.demo_state set revision=revision+1,updated_at=clock_timestamp() where id=1;
