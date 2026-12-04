-- Customer self-service signup only. Existing demo staff accounts are unaffected.
-- Identity is created by Supabase Auth; the database profile is linked only once email is confirmed.
create or replace function aqarak_internal.link_confirmed_customer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare m jsonb; u text; n text;
begin
 if TG_OP='INSERT' then
   if coalesce(new.raw_user_meta_data->>'aqarak_signup','') <> 'customer_v1' then return new; end if;
   u:=lower(trim(coalesce(new.raw_user_meta_data->>'username','')));
   n:=trim(coalesce(new.raw_user_meta_data->>'display_name',''));
   if u !~ '^[a-z0-9_.-]{3,40}$' or length(n) not between 1 and 80 or new.email is null then
     raise exception 'invalid customer signup' using errcode='22023';
   end if;
   if u in ('admin','manager','employee','accountant','customer','agent') or lower(new.email) like '%@example.com' then
     raise exception 'reserved demo identity' using errcode='22023';
   end if;
   new.raw_app_meta_data:=coalesce(new.raw_app_meta_data,'{}'::jsonb)||jsonb_build_object('aqarak_pending_customer',true,'aqarak_pending_username',u,'aqarak_pending_name',n);
 else
   if coalesce(old.raw_app_meta_data->>'aqarak_pending_customer','') <> 'true' or old.email_confirmed_at is not null then return new; end if;
   new.raw_app_meta_data:=old.raw_app_meta_data;
 end if;
 if new.email_confirmed_at is null then return new; end if;
 m:=new.raw_app_meta_data;
 u:=m->>'aqarak_pending_username'; n:=m->>'aqarak_pending_name';
 perform public.aqarak_demo_register(u,n,'');
 new.raw_app_meta_data:=(m-'aqarak_pending_customer'-'aqarak_pending_username'-'aqarak_pending_name')||jsonb_build_object('aqarak_demo',true,'aqarak_username',u,'aqarak_role','customer');
 return new;
end;
$$;
revoke all on function aqarak_internal.link_confirmed_customer() from public, anon, authenticated;
create trigger aqarak_customer_signup_insert before insert on auth.users for each row execute function aqarak_internal.link_confirmed_customer();
create trigger aqarak_customer_signup_confirm before update of email_confirmed_at on auth.users for each row when (old.email_confirmed_at is null and new.email_confirmed_at is not null) execute function aqarak_internal.link_confirmed_customer();
