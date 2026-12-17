-- Optional, private Vault-based browser-push configuration. No activation, extension creation, job or external call during migration.
begin;
alter table aqarak_internal.re_push_config
 add column vault_private uuid,
 add column vault_dispatch uuid,
 add column vault_subject text,
 add column vault_base text,
 add column vault_until timestamptz;
create function public.aqarak_push_configure_vault(p_public text,p_private text,p_dispatch text,p_subject text,p_base text,p_until timestamptz)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_private uuid;v_dispatch uuid;
begin
 if auth.role() is distinct from 'service_role' then raise exception 'Not authorized' using errcode='42501';end if;
 if p_public is null or p_private is null or p_dispatch is null or p_subject is null or p_base is null or p_until is null or p_public !~ '^[A-Za-z0-9_-]{80,120}$' or p_private !~ '^[A-Za-z0-9_-]{40,60}$' or p_dispatch !~ '^[a-f0-9]{64}$'
 or p_subject !~ '^https://[a-zA-Z0-9.-]+/?$' or p_base !~ '^https://[a-z0-9]{20}\.supabase\.co$'
 or p_until<=now() or p_until>now()+interval '72 hours' then raise exception 'Invalid push configuration';end if;
 perform pg_advisory_xact_lock(hashtextextended('aqarak-push-config',0));
 if exists(select 1 from aqarak_internal.re_push_config where enabled or vault_private is not null or vault_dispatch is not null) then raise exception 'Existing push configuration; rotate via approved procedure';end if;
 v_private:=vault.create_secret(p_private,'aqarak_push_vapid_private','AQARAK Web Push server key');
 v_dispatch:=vault.create_secret(p_dispatch,'aqarak_push_dispatch','AQARAK Web Push dispatch proof');
 update aqarak_internal.re_push_config set enabled=true,vapid_public_key=p_public,vault_private=v_private,vault_dispatch=v_dispatch,vault_subject=p_subject,vault_base=p_base,vault_until=p_until
 where singleton;
 return found;
end; $$;
-- Only the server role may request sender keys, and must present the private dispatch proof.
create function public.aqarak_push_vault_sender(p_proof text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare cfg aqarak_internal.re_push_config%rowtype;secret text;priv text;
begin
 if auth.role() is distinct from 'service_role' or p_proof is null or p_proof !~ '^[a-f0-9]{64}$' then raise exception 'Not authorized' using errcode='42501';end if;
 select * into cfg from aqarak_internal.re_push_config where singleton and enabled and vault_until>now() and vault_private is not null and vault_dispatch is not null;
 if not found then return null;end if;
 select decrypted_secret into secret from vault.decrypted_secrets where id=cfg.vault_dispatch;
 if secret is distinct from p_proof then return null;end if;
 select decrypted_secret into priv from vault.decrypted_secrets where id=cfg.vault_private;
 return jsonb_build_object('public',cfg.vapid_public_key,'private',priv,'subject',cfg.vault_subject,'base',cfg.vault_base);
end; $$;
-- Administrator-owned cron calls this; no user grant. Every execution checks expiry, so no HTTP call is made outside the approved window.
create function aqarak_internal.push_vault_tick() returns bigint language plpgsql security definer set search_path='' as $$
declare cfg aqarak_internal.re_push_config%rowtype;proof text;rid bigint;
begin
 select * into cfg from aqarak_internal.re_push_config where singleton and enabled and vault_until>now() and vault_private is not null and vault_dispatch is not null;
 if not found then return null;end if;
 if cfg.vault_base !~ '^https://[a-z0-9]{20}\.supabase\.co$' then return null;end if;
 select decrypted_secret into proof from vault.decrypted_secrets where id=cfg.vault_dispatch;
 if proof is null or proof !~ '^[a-f0-9]{64}$' then return null;end if;
 select net.http_post(url:=cfg.vault_base||'/functions/v1/aqarak-push',body:='{}'::jsonb,headers:=jsonb_build_object('Content-Type','application/json','x-aqarak-dispatch',proof),timeout_milliseconds:=60000) into rid;
 return rid;
end; $$;
create or replace function public.aqarak_push_config() returns jsonb language plpgsql security definer set search_path='' as $$
declare uid bigint:=public.aqarak_contact_self();result jsonb;
begin
 if uid is null then raise exception 'Not authorized' using errcode='42501';end if;
 select jsonb_build_object('enabled',enabled and vapid_public_key is not null and (vault_private is null or vault_until>now()),'public_key',case when enabled and (vault_private is null or vault_until>now()) then vapid_public_key end) into result from aqarak_internal.re_push_config where singleton;
 return result;
end; $$;
create or replace function public.aqarak_push_subscription(p_subscription jsonb,p_enabled boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare uid bigint:=public.aqarak_contact_self();ep text:=p_subscription->>'endpoint';
begin
 if uid is null then raise exception 'Not authorized' using errcode='42501';end if;
 if not p_enabled then update aqarak_internal.re_push_subscriptions set active=false where endpoint=ep and auth_id=auth.uid() and actor_id=uid;return true;end if;
 if not exists(select 1 from aqarak_internal.re_push_config where enabled and vapid_public_key is not null and (vault_private is null or vault_until>now())) then raise exception 'Push is disabled';end if;
 if (select count(*) from aqarak_internal.re_push_subscriptions where actor_id=uid and auth_id=auth.uid() and active)>=5 and not exists(select 1 from aqarak_internal.re_push_subscriptions where endpoint=ep and actor_id=uid and auth_id=auth.uid()) then raise exception 'Device limit reached';end if;
 insert into aqarak_internal.re_push_subscriptions(actor_id,auth_id,endpoint,p256dh,auth_secret) values(uid,auth.uid(),ep,p_subscription->'keys'->>'p256dh',p_subscription->'keys'->>'auth')
 on conflict(endpoint) do update set p256dh=excluded.p256dh,auth_secret=excluded.auth_secret,active=true,created_at=case when re_push_subscriptions.active then re_push_subscriptions.created_at else now() end
 where re_push_subscriptions.actor_id=uid and re_push_subscriptions.auth_id=auth.uid();
 if not found then raise exception 'Subscription belongs to another account' using errcode='42501';end if;
 return true;
end; $$;

revoke all on function public.aqarak_push_configure_vault(text,text,text,text,text,timestamptz),public.aqarak_push_vault_sender(text),aqarak_internal.push_vault_tick() from public,anon,authenticated;
grant execute on function public.aqarak_push_configure_vault(text,text,text,text,text,timestamptz),public.aqarak_push_vault_sender(text) to service_role;
commit;
