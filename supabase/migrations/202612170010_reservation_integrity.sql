-- Coordinate approved project reservations with the existing deal/catalog transaction.
begin;
alter table aqarak_internal.re_reservations drop constraint re_reservations_status_check;
alter table aqarak_internal.re_reservations add constraint re_reservations_status_check check(status in('pending','approved','rejected','cancelled','fulfilled'));
-- Serialize reservation changes with existing demo_state commits. The existing public contract stays identical.
alter function public.aqarak_workspace_write(text,jsonb) rename to aqarak_workspace_write_unlocked;
revoke execute on function public.aqarak_workspace_write_unlocked(text,jsonb) from public,anon,authenticated;
create function public.aqarak_workspace_write(p_action text,p_data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare ctx jsonb;a jsonb;r aqarak_internal.re_reservations;rid bigint;reason text;
begin
 if p_action in('reservation_create','reservation_review','reservation_cancel','reservation_release') then
  -- Validate identity immediately, then re-read scope after acquiring the same legacy row lock.
  perform aqarak_internal.ws_context();
  perform 1 from aqarak_internal.demo_state where id=1 for update;
 end if;
 if p_action='reservation_release' then
  ctx:=aqarak_internal.ws_context();a:=ctx->'actor';reason:=btrim(p_data->>'reason');
  if a->>'role'<>'manager' then raise exception 'Not authorized' using errcode='42501';end if;
  if coalesce(length(reason),0) not between 1 and 500 then raise exception 'Release reason required';end if;
  rid:=(p_data->>'id')::bigint;select * into strict r from aqarak_internal.re_reservations where id=rid for update;
  if r.status<>'approved' then raise exception 'Only approved reservations may be released';end if;
  update aqarak_internal.re_reservations set status='cancelled',changed_at=now() where id=rid;
  insert into aqarak_internal.re_changes(actor_id,event,entity_id,before_data,after_data) values((a->>'id')::bigint,p_action,rid,to_jsonb(r),jsonb_build_object('status','cancelled','reason',reason));
  return jsonb_build_object('id',rid,'replayed',false);
 end if;
 return public.aqarak_workspace_write_unlocked(p_action,p_data);
end; $$;
revoke execute on function public.aqarak_workspace_write(text,jsonb) from public,anon,authenticated;
grant execute on function public.aqarak_workspace_write(text,jsonb) to authenticated;
create function aqarak_internal.workspace_reservation_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare r aqarak_internal.re_reservations;before_unit jsonb;after_unit jsonb;deal jsonb;owner_name text;
begin
 for r in select * from aqarak_internal.re_reservations where status='approved' for update loop
  select x into before_unit from jsonb_array_elements(old.payload->'properties') x where (x->>'id')::bigint=r.property_id;
  select x into after_unit from jsonb_array_elements(new.payload->'properties') x where (x->>'id')::bigint=r.property_id;
  if before_unit is null or after_unit is null then raise exception 'Approved reservation prevents deleting property %',r.property_id using errcode='23514';end if;
  select x->>'username' into owner_name from jsonb_array_elements(new.payload->'accounts') x where (x->>'id')::bigint=r.customer_account and x->>'role'='customer' and x->>'active'='true';
  -- A legacy sale/rent must create a new deal for the reserved customer and update property status together.
  select x into deal from jsonb_array_elements(new.payload->'deals') x where (x->>'property_id')::bigint=r.property_id
   and not exists(select 1 from jsonb_array_elements(old.payload->'deals') y where y->'id'=x->'id') limit 1;
  if after_unit->>'status' is distinct from before_unit->>'status' or deal is not null then
   if owner_name is null or deal is null or
      not exists(select 1 from jsonb_array_elements(new.payload->'customers') c where c->'id'=deal->'customer_id' and c->>'account'=owner_name) or
      not coalesce((deal->>'kind'='sale' and after_unit->>'status'='sold') or (deal->>'kind'='rent' and after_unit->>'status'='rented'),false) or
      (select count(*) from jsonb_array_elements(new.payload->'deals') x where (x->>'property_id')::bigint=r.property_id and not exists(select 1 from jsonb_array_elements(old.payload->'deals') y where y->'id'=x->'id'))<>1
   then raise exception 'Approved reservation requires matching customer and transaction for property %',r.property_id using errcode='23514';end if;
   update aqarak_internal.re_reservations set status='fulfilled',changed_at=now() where id=r.id;
  end if;
 end loop;
 return new;
end; $$;
revoke execute on function aqarak_internal.workspace_reservation_guard() from public,anon,authenticated;
create trigger workspace_reservation_guard before update of payload on aqarak_internal.demo_state for each row execute function aqarak_internal.workspace_reservation_guard();
commit;
