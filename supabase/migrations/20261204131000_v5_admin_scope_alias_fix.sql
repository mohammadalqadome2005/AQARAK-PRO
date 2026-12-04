CREATE OR REPLACE FUNCTION aqarak_internal.commit_v5(p_expected_revision bigint, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
   q:=jsonb_set(q,'{accounts}',(select jsonb_agg(jsonb_set(o,'{active}',n->'active') order by ord) from jsonb_array_elements(s.payload->'accounts') with ordinality z(o,ord) join lateral (select acct as n from jsonb_array_elements(p_payload->'accounts') acct where acct->'id'=o->'id') t on true));
  end if;
  -- Ignore supplied read-only collections rather than letting a scoped snapshot erase hidden rows.
  result:=aqarak_internal.commit_full_v5(p_expected_revision,q);
 end if;
 if coalesce((result->>'conflict')::boolean,false) then return result; end if;
 select * into strict s from aqarak_internal.demo_state where id=1;
 return (result-'payload')||jsonb_build_object('payload',aqarak_internal.scope_v5(s.payload,a));
end;$function$
;

do $qa$
declare s aqarak_internal.demo_state%rowtype; u record; q jsonb; rr jsonb; target jsonb; 
begin
 select * into strict s from aqarak_internal.demo_state where id=1;
 begin
  select id,raw_app_meta_data m into strict u from auth.users where raw_app_meta_data->>'aqarak_username'='admin';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u.id,'role','authenticated','app_metadata',u.m)::text,true);
  q:=public.aqarak_demo_read(-1)->'payload';
  select x into strict target from jsonb_array_elements(q->'accounts') x where x->>'username'='employee';
  q:=jsonb_set(q,'{accounts}',(select jsonb_agg(case when x->'id'=target->'id' then jsonb_set(x,'{active}','false') else x end) from jsonb_array_elements(q->'accounts') x));
  rr:=public.aqarak_demo_commit(s.revision,q);if rr->>'conflict'<>'false' then raise exception 'disable failed';end if;
  select id,raw_app_meta_data m into strict u from auth.users where raw_app_meta_data->>'aqarak_username'='employee';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u.id,'role','authenticated','app_metadata',u.m)::text,true);
  begin perform public.aqarak_demo_read(-1);raise exception 'disabled user was admitted';exception when insufficient_privilege then null;end;
  raise exception using errcode='P9001',message='rollback account test';
 exception when sqlstate 'P9001' then null;end;
 if (select payload from aqarak_internal.demo_state where id=1) is distinct from s.payload then raise exception 'fixture escaped rollback';end if;
 select id,raw_app_meta_data m into strict u from auth.users where raw_app_meta_data->>'aqarak_username'='employee';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u.id,'role','authenticated','app_metadata',u.m)::text,true);
 q:=public.aqarak_demo_read(-1)->'payload';
 select x into strict target from jsonb_array_elements(s.payload->'deals') x where x->'employee_id' is distinct from q->'accounts'->0->'id' limit 1;
 begin
  perform public.aqarak_demo_commit(s.revision,jsonb_set(q,'{deals}',(q->'deals')||jsonb_build_array(target)));
  raise exception 'cross employee deal accepted';
 exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims','{}',true);
end;$qa$;