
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
