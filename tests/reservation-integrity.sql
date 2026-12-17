\set ON_ERROR_STOP on
do $$ begin if current_database()<>'aqarak_expansion_test' then raise exception 'Fixture only';end if;end $$;
\ir ../supabase/migrations/202612170010_reservation_integrity.sql
-- Rehearse both legacy deal outcomes in a rolled-back transaction; keep fixture baseline unchanged.
begin;
do $$ declare p jsonb;v jsonb; begin
 select payload into p from aqarak_internal.demo_state where id=1;
 v:=jsonb_set(p,'{properties,1,status}','"sold"');
 begin
  update aqarak_internal.demo_state set payload=jsonb_set(v,'{deals}',(v->'deals')||'[{"id":300,"property_id":11,"customer_id":60,"kind":"sale"}]'::jsonb) where id=1;
  raise exception 'Reserved unit sold to another client';
 exception when check_violation then null;end;
 update aqarak_internal.demo_state set payload=jsonb_set(v,'{deals}',(v->'deals')||'[{"id":300,"property_id":11,"customer_id":40,"kind":"sale"}]'::jsonb) where id=1;
 if (select status from aqarak_internal.re_reservations where id=1)<>'fulfilled' then raise exception 'Reservation not reconciled';end if;
end $$;
rollback;
begin;
set role authenticated;
select public.fixture_identity(1,'fixture_manager','manager');
select public.aqarak_workspace_write('reservation_release','{"id":1,"reason":"Fixture release"}');
reset role;
do $$ begin if (select status from aqarak_internal.re_reservations where id=1)<>'cancelled' then raise exception 'Release failed';end if;end $$;
rollback;
do $$ begin
 if has_function_privilege('authenticated','public.aqarak_workspace_write_unlocked(text,jsonb)','EXECUTE') then raise exception 'Unlocked RPC exposed';end if;
 if (select status from aqarak_internal.re_reservations where id=1)<>'approved' then raise exception 'Fixture rollback damaged';end if;
end $$;
\echo PASS approved reservation/legacy deal coordination, wrong customer denial, manager release and rollback.
