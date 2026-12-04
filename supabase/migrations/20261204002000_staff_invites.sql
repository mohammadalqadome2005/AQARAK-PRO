-- Demo staff invitation: administrator grants a specific role to a one-time invitation.
create table if not exists aqarak_internal.staff_invites (
 code_hash bytea primary key, email text not null, username text not null unique,
 display_name text not null, staff_role text not null check(staff_role in ('manager','employee','accountant')),
 created_by uuid not null, expires_at timestamptz not null
);
alter table aqarak_internal.staff_invites enable row level security;
revoke all on aqarak_internal.staff_invites from public,anon,authenticated;
create or replace function aqarak_internal.issue_staff_invite(p_email text,p_username text,p_name text,p_role text)
returns text language plpgsql security definer set search_path='' as $$
declare actor_role text; code text; u text:=lower(trim(coalesce(p_username,''))); e text:=lower(trim(coalesce(p_email,''))); n text:=trim(coalesce(p_name,''));
begin
 if auth.uid() is null then raise exception 'authentication required' using errcode='42501'; end if;
 select a->>'role' into actor_role from aqarak_internal.demo_state s cross join lateral jsonb_array_elements(s.payload->'accounts') a
 where s.id=1 and a->>'username'=auth.jwt()->'app_metadata'->>'aqarak_username' and a->>'active'='true'
 and a->>'role'=auth.jwt()->'app_metadata'->>'aqarak_role' and auth.jwt()->'app_metadata'->>'aqarak_demo'='true';
 if not coalesce(actor_role='admin' and p_role in ('manager','employee','accountant') or actor_role='manager' and p_role in ('employee','accountant'),false) then
 raise exception 'not authorized' using errcode='42501'; end if;
 if u !~ '^[a-z0-9_.-]{3,40}$' or u in ('admin','manager','employee','accountant','customer','agent') or length(n) not between 1 and 80 or length(e)>254 or e !~ '^[^ @]+@[^ @]+\.[^ @]+$' or e like '%@example.com' then raise exception 'invalid invitation' using errcode='22023'; end if;
 if exists(select 1 from aqarak_internal.demo_state s cross join lateral jsonb_array_elements(s.payload->'accounts') a where s.id=1 and a->>'username'=u) or exists(select 1 from auth.users where lower(email)=e) then raise exception 'account already exists' using errcode='23505'; end if;
 delete from aqarak_internal.staff_invites where expires_at<=now();
 code:=replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-','');
 insert into aqarak_internal.staff_invites values(sha256(convert_to(code,'UTF8')),e,u,n,p_role,auth.uid(),now()+interval '24 hours');
 return code;
end;$$;
revoke all on function aqarak_internal.issue_staff_invite(text,text,text,text) from public,anon;
grant execute on function aqarak_internal.issue_staff_invite(text,text,text,text) to authenticated;
create or replace function public.aqarak_invite_staff(p_email text,p_username text,p_name text,p_role text)
returns text language sql security invoker set search_path='' as $$ select aqarak_internal.issue_staff_invite(p_email,p_username,p_name,p_role) $$;
revoke all on function public.aqarak_invite_staff(text,text,text,text) from public,anon;
grant execute on function public.aqarak_invite_staff(text,text,text,text) to authenticated;

create or replace function aqarak_internal.link_confirmed_customer()
returns trigger language plpgsql security definer set search_path='' as $$
declare m jsonb; u text; n text; invite text; v aqarak_internal.staff_invites%rowtype; s aqarak_internal.demo_state%rowtype; aid integer;
begin
 if TG_OP='INSERT' then
   if coalesce(new.raw_user_meta_data->>'aqarak_signup','') <> 'customer_v1' then return new; end if;
   u:=lower(trim(coalesce(new.raw_user_meta_data->>'username','')));
   n:=trim(coalesce(new.raw_user_meta_data->>'display_name',''));
   invite:=coalesce(new.raw_user_meta_data->>'invite_code','');
   if u !~ '^[a-z0-9_.-]{3,40}$' or length(n) not between 1 and 80 or new.email is null or u in ('admin','manager','employee','accountant','customer','agent') or lower(new.email) like '%@example.com' then raise exception 'invalid signup' using errcode='22023'; end if;
   if exists(select 1 from aqarak_internal.demo_state ds cross join lateral jsonb_array_elements(ds.payload->'accounts') a where ds.id=1 and a->>'username'=u) then raise exception 'username already exists' using errcode='23505'; end if;
   if invite<>'' then
      select * into v from aqarak_internal.staff_invites where code_hash=sha256(convert_to(invite,'UTF8')) and email=lower(new.email) and username=u and expires_at>now();
      if not found then raise exception 'invalid or expired invitation' using errcode='42501'; end if;
   elsif exists(select 1 from aqarak_internal.staff_invites where username=u and expires_at>now()) then raise exception 'username reserved' using errcode='23505'; end if;
   new.raw_app_meta_data:=coalesce(new.raw_app_meta_data,'{}'::jsonb)||jsonb_build_object('aqarak_pending_customer',true,'aqarak_pending_username',u,'aqarak_pending_name',n,'aqarak_pending_invite',case when invite<>'' then encode(v.code_hash,'hex') else '' end);
   new.raw_user_meta_data:=new.raw_user_meta_data-'invite_code';
 else
   if coalesce(old.raw_app_meta_data->>'aqarak_pending_customer','') <> 'true' or old.email_confirmed_at is not null then return new; end if;
   new.raw_app_meta_data:=old.raw_app_meta_data;
 end if;
 if new.email_confirmed_at is null then return new; end if;
 m:=new.raw_app_meta_data; u:=m->>'aqarak_pending_username'; n:=m->>'aqarak_pending_name';
 if coalesce(m->>'aqarak_pending_invite','')<>'' then
   select * into v from aqarak_internal.staff_invites where code_hash=decode(m->>'aqarak_pending_invite','hex') and email=lower(new.email) and username=u and expires_at>now() for update;
   if not found then raise exception 'invalid or expired invitation' using errcode='42501'; end if;
   select * into s from aqarak_internal.demo_state where id=1 for update;
   if jsonb_array_length(s.payload->'accounts')>=100 or exists(select 1 from jsonb_array_elements(s.payload->'accounts') a where a->>'username'=u) then raise exception 'account unavailable'; end if;
   select coalesce(max((a->>'id')::integer),0)+1 into aid from jsonb_array_elements(s.payload->'accounts') a;
   update aqarak_internal.demo_state set revision=revision+1,updated_at=clock_timestamp(),payload=jsonb_set(s.payload,'{accounts}',(s.payload->'accounts')||jsonb_build_array(jsonb_build_object('id',aid,'username',u,'name',v.display_name,'password','demo123','role',v.staff_role,'active',true))) where id=1;
   delete from aqarak_internal.staff_invites where code_hash=v.code_hash;
 else perform public.aqarak_demo_register(u,n,''); end if;
 new.raw_app_meta_data:=(m-'aqarak_pending_customer'-'aqarak_pending_username'-'aqarak_pending_name'-'aqarak_pending_invite')||jsonb_build_object('aqarak_demo',true,'aqarak_username',u,'aqarak_role',coalesce(v.staff_role,'customer'));
 return new;
end;$$;
revoke all on function aqarak_internal.link_confirmed_customer() from public,anon,authenticated;
