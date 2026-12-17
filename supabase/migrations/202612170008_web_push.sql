-- Opt-in browser push, disabled until a staging VAPID key and scheduler are approved.
begin;
create table aqarak_internal.re_push_config (
 singleton boolean primary key default true check(singleton), enabled boolean not null default false,
 vapid_public_key text check(length(vapid_public_key) between 80 and 120)
);
insert into aqarak_internal.re_push_config(singleton) values(true);
create table aqarak_internal.re_push_subscriptions (
 id bigint generated always as identity primary key, actor_id bigint not null, auth_id uuid not null,
 endpoint text not null unique check(length(endpoint)<=2000 and endpoint~'^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com)/[^[:cntrl:] ]+$'),
 p256dh text not null check(p256dh~'^[A-Za-z0-9_-]{80,120}$'),auth_secret text not null check(auth_secret~'^[A-Za-z0-9_-]{16,40}$'),
 active boolean not null default true, created_at timestamptz not null default now()
);
create table aqarak_internal.re_push_deliveries (
 subscription_id bigint not null references aqarak_internal.re_push_subscriptions(id),
 event_id bigint not null references public.aqarak_contact_events(id),
 state text not null default 'claimed' check(state in('claimed','sent','failed','expired')),
 claimed_at timestamptz not null default now(),finished_at timestamptz,primary key(subscription_id,event_id)
);
alter table aqarak_internal.re_push_config enable row level security;
alter table aqarak_internal.re_push_subscriptions enable row level security;
alter table aqarak_internal.re_push_deliveries enable row level security;
revoke all on aqarak_internal.re_push_config,aqarak_internal.re_push_subscriptions,aqarak_internal.re_push_deliveries from public,anon,authenticated;
create function public.aqarak_push_config() returns jsonb language plpgsql security definer set search_path='' as $$
declare uid bigint:=public.aqarak_contact_self();result jsonb;
begin
 if uid is null then raise exception 'Not authorized' using errcode='42501';end if;
 select jsonb_build_object('enabled',enabled and vapid_public_key is not null,'public_key',case when enabled then vapid_public_key end) into result from aqarak_internal.re_push_config where singleton;
 return result;
end; $$;
create function public.aqarak_push_subscription(p_subscription jsonb,p_enabled boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare uid bigint:=public.aqarak_contact_self();ep text:=p_subscription->>'endpoint';
begin
 if uid is null then raise exception 'Not authorized' using errcode='42501';end if;
 if not p_enabled then update aqarak_internal.re_push_subscriptions set active=false where endpoint=ep and auth_id=auth.uid() and actor_id=uid;return true;end if;
 if not exists(select 1 from aqarak_internal.re_push_config where enabled and vapid_public_key is not null) then raise exception 'Push is disabled';end if;
 if (select count(*) from aqarak_internal.re_push_subscriptions where actor_id=uid and auth_id=auth.uid() and active)>=5 and not exists(select 1 from aqarak_internal.re_push_subscriptions where endpoint=ep and actor_id=uid and auth_id=auth.uid()) then raise exception 'Device limit reached';end if;
 insert into aqarak_internal.re_push_subscriptions(actor_id,auth_id,endpoint,p256dh,auth_secret) values(uid,auth.uid(),ep,p_subscription->'keys'->>'p256dh',p_subscription->'keys'->>'auth')
 on conflict(endpoint) do update set p256dh=excluded.p256dh,auth_secret=excluded.auth_secret,active=true,created_at=case when re_push_subscriptions.active then re_push_subscriptions.created_at else now() end
 where re_push_subscriptions.actor_id=uid and re_push_subscriptions.auth_id=auth.uid();
 if not found then raise exception 'Subscription belongs to another account' using errcode='42501';end if;
 return true;
end; $$;
-- Server-only dispatch. A claimed record prevents duplicate automatic delivery attempts.
create function public.aqarak_push_claim() returns jsonb language plpgsql security definer set search_path='' as $$
declare p jsonb;result jsonb;
begin
 if not exists(select 1 from aqarak_internal.re_push_config where enabled and vapid_public_key is not null) then return '[]'::jsonb;end if;
 perform pg_advisory_xact_lock(hashtextextended('aqarak-push-dispatch',0));
 select payload into strict p from aqarak_internal.demo_state where id=1;
 with eligible as (
  select s.id subscription_id,e.id event_id
  from aqarak_internal.re_push_subscriptions s join public.aqarak_contact_events e on e.recipient=s.actor_id and e.created_at>=s.created_at and e.created_at>now()-interval '1 day' and e.read_at is null
  join auth.users u on u.id=s.auth_id
  where s.active and exists(select 1 from jsonb_array_elements(p->'accounts') a where (a->>'id')::bigint=s.actor_id and a->>'active'='true' and a->>'role' in('manager','employee','accountant','customer') and a->>'username'=u.raw_app_meta_data->>'aqarak_username' and a->>'role'=u.raw_app_meta_data->>'aqarak_role')
    and not exists(select 1 from aqarak_internal.re_push_deliveries d where d.subscription_id=s.id and d.event_id=e.id)
  order by e.id limit 10
 ), claimed as (insert into aqarak_internal.re_push_deliveries(subscription_id,event_id) select subscription_id,event_id from eligible on conflict do nothing returning subscription_id,event_id)
 select coalesce(jsonb_agg(jsonb_build_object('subscription_id',s.id,'event_id',c.event_id,'endpoint',s.endpoint,'keys',jsonb_build_object('p256dh',s.p256dh,'auth',s.auth_secret))),'[]') into result from claimed c join aqarak_internal.re_push_subscriptions s on s.id=c.subscription_id;
 return result;
end; $$;
create function public.aqarak_push_finish(p_subscription bigint,p_event bigint,p_status text) returns void language plpgsql security definer set search_path='' as $$
begin
 if p_status not in('sent','failed','expired') then raise exception 'Invalid status';end if;
 update aqarak_internal.re_push_deliveries set state=p_status,finished_at=now() where subscription_id=p_subscription and event_id=p_event and state='claimed';
 if p_status='expired' and found then update aqarak_internal.re_push_subscriptions set active=false where id=p_subscription;end if;
end; $$;
revoke execute on function public.aqarak_push_config(),public.aqarak_push_subscription(jsonb,boolean),public.aqarak_push_claim(),public.aqarak_push_finish(bigint,bigint,text) from public,anon,authenticated;
grant execute on function public.aqarak_push_config(),public.aqarak_push_subscription(jsonb,boolean) to authenticated;
grant execute on function public.aqarak_push_claim(),public.aqarak_push_finish(bigint,bigint,text) to service_role;
commit;
