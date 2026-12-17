\set ON_ERROR_STOP on
-- ONLY run in the disposable aqarak_expansion_test database.
do $$ begin if current_database()<>'aqarak_expansion_test' then raise exception 'Refusing to run outside disposable test DB'; end if; end $$;
create role anon nologin;
create role authenticated nologin;
create schema auth;
create schema aqarak_internal;
create table auth.users(id uuid primary key,raw_app_meta_data jsonb not null);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
create function auth.jwt() returns jsonb language sql stable as $$select current_setting('request.jwt.claims',true)::jsonb$$;
create table aqarak_internal.demo_state(id integer primary key,revision bigint,payload jsonb,updated_at timestamptz);
-- Existing v5 actor contract, reproduced for synthetic isolated tests.
create function aqarak_internal.actor(p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare m jsonb; a jsonb;
begin
 if auth.uid() is null then raise exception 'authentication required' using errcode='42501'; end if;
 select raw_app_meta_data into m from auth.users where id=auth.uid();
 if m->>'aqarak_demo' is distinct from 'true' or m->>'aqarak_username' is distinct from auth.jwt()->'app_metadata'->>'aqarak_username' or m->>'aqarak_role' is distinct from auth.jwt()->'app_metadata'->>'aqarak_role' then raise exception 'identity mismatch' using errcode='42501'; end if;
 select x into a from jsonb_array_elements(p->'accounts') x where x->>'username'=m->>'aqarak_username' and x->>'role'=m->>'aqarak_role' and x->>'active'='true';
 if a is null then raise exception 'inactive account' using errcode='42501'; end if;
 return a;
end; $$;
insert into auth.users select ('00000000-0000-4000-8000-'||lpad(id::text,12,'0'))::uuid,jsonb_build_object('aqarak_demo',true,'aqarak_username',username,'aqarak_role',role)
from (values(1,'fixture_manager','manager'),(2,'fixture_employee','employee'),(3,'fixture_accountant','accountant'),(4,'fixture_customer','customer'),(5,'fixture_admin','admin'),(6,'fixture_other','customer'),(7,'fixture_disabled','employee')) v(id,username,role);
insert into aqarak_internal.demo_state values(1,1,'{
 "accounts":[{"id":1,"username":"fixture_manager","role":"manager","active":true},{"id":2,"username":"fixture_employee","role":"employee","active":true},{"id":3,"username":"fixture_accountant","role":"accountant","active":true},{"id":4,"username":"fixture_customer","role":"customer","active":true},{"id":5,"username":"fixture_admin","role":"admin","active":true},{"id":6,"username":"fixture_other","role":"customer","active":true},{"id":7,"username":"fixture_disabled","role":"employee","active":false}],
 "properties":[{"id":10,"title":"Unit one","price":100.005,"status":"sold"},{"id":11,"title":"Unit two","price":200,"status":"available"}],
 "customers":[{"id":40,"account":"fixture_customer"},{"id":60,"account":"fixture_other"}],
 "deals":[{"id":100,"kind":"sale","amount":100.005,"date":"2026-12-01","title":"Unit one","property_id":10,"customer_id":40,"employee_id":2},{"id":200,"kind":"rent","amount":50,"date":"2026-12-01","end_date":"2027-12-01","title":"Unit two","property_id":11,"customer_id":60,"employee_id":1}]
}',now());
\ir ../supabase/migrations/202612170001_expansion_phase1.sql
create function public.fixture_identity(num int,username text,role text) returns void language plpgsql as $$
begin
 perform set_config('request.jwt.claim.sub','00000000-0000-4000-8000-'||lpad(num::text,12,'0'),false);
 perform set_config('request.jwt.claims',jsonb_build_object('app_metadata',jsonb_build_object('aqarak_demo',true,'aqarak_username',username,'aqarak_role',role))::text,false);
end; $$;
set role authenticated;
select public.fixture_identity(1,'fixture_manager','manager');
select public.aqarak_expansion_write('project_create','{"name":"Project","location":"Amman","developer":"Developer"}');
select public.aqarak_expansion_write('unit_link','{"project_id":1,"property_id":10}');
select public.aqarak_expansion_write('contract_create','{"deal_id":100,"kind":"investment","down_payment":25.001,"count":2,"months":1,"first_due":"2027-01-01"}');
select public.aqarak_expansion_write('contract_create','{"deal_id":200,"kind":"rent","rental_total":600,"down_payment":0,"count":12,"months":1,"first_due":"2026-12-01"}');
do $$ declare c jsonb; begin
 c:=public.aqarak_expansion_read();
 if jsonb_array_length(c->'projects')<>1 or jsonb_array_length(c->'contracts')<>2 then raise exception 'project/contract counts'; end if;
 if (select sum((i->>'amount')::numeric) from jsonb_array_elements(c->'contracts'->0->'installments') i)<>100.005 then raise exception 'schedule total'; end if;
 if (c->'contracts'->1->>'total')::numeric<>600 then raise exception 'rental total must not equal monthly rent'; end if;
 begin perform public.aqarak_expansion_write('contract_create','{"deal_id":100,"kind":"sale","down_payment":0,"count":1,"months":1,"first_due":"2026-12-01"}'); raise exception 'duplicate contract permitted'; exception when unique_violation then null; end;
 begin perform public.aqarak_expansion_write('contract_archive','{"contract_id":1}'); raise exception 'archive should reject outstanding balance'; exception when raise_exception then if sqlerrm<>'Outstanding balance' then raise; end if; end;
end $$;
select public.fixture_identity(3,'fixture_accountant','accountant');
select public.aqarak_expansion_write('payment_record','{"installment_id":1,"request_id":"00000000-0000-4000-8000-000000000001","amount":10.001}');
do $$ declare result jsonb; begin
 result:=public.aqarak_expansion_write('payment_record','{"installment_id":1,"request_id":"00000000-0000-4000-8000-000000000001","amount":10.001}');
 if result->>'replayed'<>'true' then raise exception 'idempotency failed'; end if;
 begin perform public.aqarak_expansion_write('payment_record','{"installment_id":1,"request_id":"00000000-0000-4000-8000-000000000002","amount":15.001}'); raise exception 'overpayment permitted'; exception when raise_exception then if sqlerrm<>'Amount exceeds outstanding balance' then raise; end if; end;
 if public.aqarak_ai_permission() then raise exception 'accountant AI permission'; end if;
end $$;
select public.fixture_identity(2,'fixture_employee','employee');
do $$ begin
 if jsonb_array_length(public.aqarak_expansion_read()->'contracts')<>1 then raise exception 'employee scope failed'; end if;
 if not public.aqarak_ai_permission() then raise exception 'employee AI permission'; end if;
 begin perform public.aqarak_expansion_write('payment_record','{}'); raise exception 'employee write permitted'; exception when insufficient_privilege then null; end;
end $$;
select public.fixture_identity(4,'fixture_customer','customer');
do $$ begin
 if jsonb_array_length(public.aqarak_expansion_read()->'contracts')<>1 or public.aqarak_expansion_read()->'contracts'->0->>'deal_id'<>'100' then raise exception 'customer isolation'; end if;
 if public.aqarak_ai_permission() then raise exception 'customer AI permitted'; end if;
end $$;
select public.fixture_identity(6,'fixture_other','customer');
do $$ begin
 if jsonb_array_length(public.aqarak_expansion_read()->'contracts')<>1 or public.aqarak_expansion_read()->'contracts'->0->>'deal_id'<>'200' then raise exception 'second customer isolation'; end if;
end $$;
select public.fixture_identity(5,'fixture_admin','admin');
do $$ begin
 if not public.aqarak_ai_permission() then raise exception 'admin AI denied'; end if;
 begin perform public.aqarak_expansion_read(); raise exception 'admin financial data permitted'; exception when insufficient_privilege then null; end;
 begin perform public.aqarak_expansion_write('project_create','{}'); raise exception 'admin project write permitted'; exception when insufficient_privilege then null; end;
end $$;
-- The quota check is atomic and scoped to the active actor.
do $$ begin
 for i in 1..10 loop
  if not public.aqarak_ai_take_quota() then raise exception 'quota denied before limit'; end if;
 end loop;
 if public.aqarak_ai_take_quota() then raise exception 'minute quota not enforced'; end if;
end $$;
select public.fixture_identity(4,'fixture_customer','customer');
do $$ begin
 begin perform public.aqarak_ai_take_quota(); raise exception 'customer quota accepted'; exception when insufficient_privilege then null; end;
end $$;
select public.fixture_identity(7,'fixture_disabled','employee');
do $$ begin
 begin perform public.aqarak_expansion_read(); raise exception 'inactive account accepted'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
 if (select count(*) from aqarak_internal.re_collection)<>1 then raise exception 'duplicate payment stored'; end if;
 if (select revision from aqarak_internal.demo_state where id=1)<>1 then raise exception 'legacy data modified'; end if;
 if has_function_privilege('anon','public.aqarak_expansion_read()','EXECUTE') then raise exception 'anon execute permission'; end if;
 if has_table_privilege('authenticated','aqarak_internal.re_collection','SELECT') then raise exception 'table exposed'; end if;
end $$;
\echo PASS isolated projects, contracts, installment accuracy, partial collection, replay protection, role isolation and legacy revision

-- Isolated acceptance of shared free-plan budget; no live provider requests.
\ir ../supabase/migrations/202612170002_ai_free_cloudflare.sql
truncate aqarak_internal.re_ai_quota;
set role authenticated;
select public.fixture_identity(1,'fixture_manager','manager');
do $$ begin
 for i in 1..10 loop
  if not public.aqarak_ai_take_free_quota() then raise exception 'manager free quota denied'; end if;
 end loop;
 if public.aqarak_ai_take_free_quota() then raise exception 'actor minute cap bypassed'; end if;
end $$;
select public.fixture_identity(2,'fixture_employee','employee');
do $$ begin
 for i in 1..10 loop
  if not public.aqarak_ai_take_free_quota() then raise exception 'employee free quota denied'; end if;
 end loop;
end $$;
select public.fixture_identity(5,'fixture_admin','admin');
do $$ begin
 for i in 1..10 loop
  if not public.aqarak_ai_take_free_quota() then raise exception 'admin free quota denied'; end if;
 end loop;
end $$;
reset role;
-- Simulate passage of a minute only inside this disposable test database.
update aqarak_internal.re_ai_quota set minute_bucket=minute_bucket-interval '1 minute' where actor_id=1;
set role authenticated;
select public.fixture_identity(1,'fixture_manager','manager');
do $$ begin
 if public.aqarak_ai_take_free_quota() then raise exception 'shared daily cap bypassed'; end if;
end $$;
select public.fixture_identity(3,'fixture_accountant','accountant');
do $$ begin
 begin perform public.aqarak_ai_take_free_quota(); raise exception 'accountant free quota accepted'; exception when insufficient_privilege then null; end;
end $$;
select public.fixture_identity(4,'fixture_customer','customer');
do $$ begin
 begin perform public.aqarak_ai_take_free_quota(); raise exception 'customer free quota accepted'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ begin
 if (select request_count from aqarak_internal.re_ai_free_daily)<>30 then raise exception 'incorrect shared count'; end if;
 if (select daily_count from aqarak_internal.re_ai_quota where actor_id=1)<>10 then raise exception 'denied request consumed actor quota'; end if;
 if has_function_privilege('anon','public.aqarak_ai_take_free_quota()','EXECUTE') or has_table_privilege('authenticated','aqarak_internal.re_ai_free_daily','SELECT') then raise exception 'free quota exposed'; end if;
 if (select revision from aqarak_internal.demo_state where id=1)<>1 then raise exception 'legacy data modified'; end if;
end $$;
\echo PASS shared free AI daily quota, role isolation, actor minute limit and legacy revision.
