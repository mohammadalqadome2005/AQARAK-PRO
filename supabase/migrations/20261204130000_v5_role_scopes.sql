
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
-- All existing data remains untouched; only bump revision to invalidate client snapshots.
update aqarak_internal.demo_state set revision=revision+1,updated_at=clock_timestamp() where id=1;
