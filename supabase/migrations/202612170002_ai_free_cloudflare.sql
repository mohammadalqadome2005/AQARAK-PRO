-- Cloudflare Workers Free only: a shared, transactional daily request guard.
-- This migration changes no existing data or accounts. Apply only after approval/backup.
begin;
create table aqarak_internal.re_ai_free_daily (
 usage_day date primary key,
 request_count integer not null check (request_count between 0 and 30)
);
alter table aqarak_internal.re_ai_free_daily enable row level security;
revoke all on aqarak_internal.re_ai_free_daily from public,anon,authenticated;

create function public.aqarak_ai_take_free_quota() returns boolean
language plpgsql security definer set search_path='' as $$
declare d date:=(statement_timestamp() at time zone 'UTC')::date; n integer;
begin
 -- Active verified identity and existing role allowlist, not editable user metadata.
 if public.aqarak_ai_permission() is distinct from true then
  raise exception 'Not authorized' using errcode='42501';
 end if;
 insert into aqarak_internal.re_ai_free_daily(usage_day,request_count) values(d,0)
 on conflict(usage_day) do nothing;
 -- Lock the shared counter: parallel requests cannot consume the same slot.
 select request_count into strict n from aqarak_internal.re_ai_free_daily where usage_day=d for update;
 if n>=30 then return false; end if;
 if public.aqarak_ai_take_quota() is distinct from true then return false; end if;
 update aqarak_internal.re_ai_free_daily set request_count=request_count+1 where usage_day=d;
 return true;
end; $$;
revoke execute on function public.aqarak_ai_take_free_quota() from public,anon,authenticated;
grant execute on function public.aqarak_ai_take_free_quota() to authenticated;
commit;
