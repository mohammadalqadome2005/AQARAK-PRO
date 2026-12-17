-- Additive private messaging, support, notifications and in-app marketing.
begin;
create table aqarak_internal.re_threads(
 id bigint generated always as identity primary key,
 a bigint not null,b bigint not null,kind text not null check(kind in('chat','support')),
 subject text not null default '' check(length(subject)<=160),
 state text not null default 'open' check(state in('open','resolved','closed')),
 property_id bigint,contract_id bigint references aqarak_internal.re_contracts(id),
 investment_id bigint references aqarak_internal.re_investments(id),
 created_at timestamptz not null default now(),check(a<>b)
);
create unique index re_threads_pair on aqarak_internal.re_threads(least(a,b),greatest(a,b)) where kind='chat' and num_nonnulls(property_id,contract_id,investment_id)=0;
create table aqarak_internal.re_messages(
 id bigint generated always as identity primary key,
 thread_id bigint not null references aqarak_internal.re_threads(id),
 author bigint not null,request_id uuid not null unique,
 body text not null default '' check(length(body)<=4000),
 filename text,media_type text,blob bytea,
 created_at timestamptz not null default now(),read_at timestamptz,
 check(length(btrim(body))>0 or blob is not null),
 check((blob is null and filename is null and media_type is null) or
 (octet_length(blob) between 1 and 1048576 and length(filename) between 1 and 120 and media_type in ('application/pdf','image/png','image/jpeg','image/webp','text/plain','text/csv','audio/webm','audio/ogg','audio/mp4','audio/wav')))
);
create index re_messages_thread on aqarak_internal.re_messages(thread_id,id desc);
create table aqarak_internal.re_campaigns(
 id bigint generated always as identity primary key, title text not null check(length(btrim(title)) between 1 and 160),
 body text not null check(length(btrim(body)) between 1 and 2000),
 property_id bigint,start_at timestamptz not null,end_at timestamptz not null,
 audience text not null check(audience in('all','customer','employee','manager','accountant')),
 kind text not null check(kind in('banner','offer','featured')),enabled boolean not null default false,created_by bigint not null,
 check(end_at>start_at)
);
create table aqarak_internal.re_campaign_views(
 campaign_id bigint not null references aqarak_internal.re_campaigns(id),viewer bigint not null,
 first_seen timestamptz not null default now(),clicked_at timestamptz,primary key(campaign_id,viewer)
);
create table aqarak_internal.re_notification_preferences(
 actor_id bigint primary key,marketing boolean not null default true,reminders boolean not null default true
);
-- Sparse publication-safe notifications: no private message/document content is ever present.
create table public.aqarak_contact_events(
 id bigint generated always as identity primary key,
 recipient bigint not null,kind text not null,entity_id bigint not null,
 created_at timestamptz not null default now(),read_at timestamptz,
 event_key text unique
);
create index aqarak_contact_events_recipient on public.aqarak_contact_events(recipient,id desc);
alter table aqarak_internal.re_threads enable row level security;
alter table aqarak_internal.re_messages enable row level security;
alter table aqarak_internal.re_campaigns enable row level security;
alter table aqarak_internal.re_campaign_views enable row level security;
alter table aqarak_internal.re_notification_preferences enable row level security;
alter table public.aqarak_contact_events enable row level security;
revoke all on aqarak_internal.re_threads,aqarak_internal.re_messages,aqarak_internal.re_campaigns,aqarak_internal.re_campaign_views,aqarak_internal.re_notification_preferences,public.aqarak_contact_events from public,anon,authenticated;
create function public.aqarak_contact_self() returns bigint language plpgsql security definer set search_path='' as $$
declare c jsonb;
begin
 c:=aqarak_internal.ws_context()->'actor';
 if c->>'role' not in ('manager','employee','accountant','customer') then return null;end if;
 return (c->>'id')::bigint;
exception when insufficient_privilege then return null;
end; $$;
revoke execute on function public.aqarak_contact_self() from public,anon,authenticated;
grant execute on function public.aqarak_contact_self() to authenticated;
grant select on public.aqarak_contact_events to authenticated;
create policy re_contact_events_own on public.aqarak_contact_events for select to authenticated using(recipient=(select public.aqarak_contact_self()));
do $$ begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime' and not puballtables) then execute 'alter publication supabase_realtime add table public.aqarak_contact_events';end if;
end $$;
create function aqarak_internal.contact_allowed(p jsonb,a jsonb,b jsonb) returns boolean language sql stable set search_path='' as $$
 select coalesce(a->>'active'='true' and b->>'active'='true' and a->'id'<>b->'id' and a->>'role' in ('manager','employee','accountant','customer') and b->>'role' in ('manager','employee','accountant','customer') and (
  a->>'role'='manager' or b->>'role'='manager' or
  (a->>'role'<>'customer' and b->>'role'<>'customer') or
  exists(select 1 from jsonb_array_elements(p->'deals') d join lateral jsonb_array_elements(p->'customers') c on c->'id'=d->'customer_id' where
   (a->>'role'='employee' and b->>'role'='customer' and d->'employee_id'=a->'id' and c->>'account'=b->>'username')
   or (b->>'role'='employee' and a->>'role'='customer' and d->'employee_id'=b->'id' and c->>'account'=a->>'username'))
 ),false)
$$;
create function aqarak_internal.contact_thread(p jsonb,a jsonb,tid bigint) returns aqarak_internal.re_threads language plpgsql security definer set search_path='' as $$
declare t aqarak_internal.re_threads;other jsonb;uid bigint:=(a->>'id')::bigint;
begin
 select * into t from aqarak_internal.re_threads x where x.id=tid and uid in (x.a,x.b);
 if not found then raise exception 'Thread unavailable' using errcode='42501';end if;
 select x into other from jsonb_array_elements(p->'accounts') x where (x->>'id')::bigint=case when t.a=uid then t.b else t.a end;
 if not aqarak_internal.contact_allowed(p,a,other) then raise exception 'Thread unavailable' using errcode='42501';end if;
 return t;
end; $$;
create function aqarak_internal.contact_event(who bigint,k text,entity bigint,unique_key text default null) returns void
language sql security definer set search_path='' as $$
 insert into public.aqarak_contact_events(recipient,kind,entity_id,event_key) values(who,k,entity,unique_key) on conflict(event_key) do nothing
$$;
revoke execute on function aqarak_internal.contact_allowed(jsonb,jsonb,jsonb),aqarak_internal.contact_thread(jsonb,jsonb,bigint),aqarak_internal.contact_event(bigint,text,bigint,text) from public,anon,authenticated;
create function public.aqarak_contact_read(p_thread bigint default null,p_before bigint default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c jsonb:=aqarak_internal.ws_context();p jsonb:=c->'payload';a jsonb:=c->'actor';uid bigint:=(a->>'id')::bigint;r text:=a->>'role';contacts jsonb;threads jsonb;messages jsonb:='[]';events jsonb;campaigns jsonb;pref jsonb;t aqarak_internal.re_threads;
begin
 if r not in ('manager','employee','accountant','customer') then raise exception 'Not authorized' using errcode='42501';end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',x->'id','name',coalesce(x->>'name',x->>'username'),'role',x->>'role')),'[]') into contacts from jsonb_array_elements(p->'accounts') x where aqarak_internal.contact_allowed(p,a,x);
 select coalesce(jsonb_agg(jsonb_build_object('id',j.id,'other',case when j.a=uid then j.b else j.a end,'kind',j.kind,'subject',j.subject,'state',j.state,'property_id',j.property_id,'contract_id',j.contract_id,'investment_id',j.investment_id,'unread',(select count(*) from aqarak_internal.re_messages m where m.thread_id=j.id and m.author<>uid and m.read_at is null)) order by j.id desc),'[]') into threads from aqarak_internal.re_threads j where uid in(j.a,j.b) and exists(select 1 from jsonb_array_elements(contacts) x where (x->>'id')::bigint=case when j.a=uid then j.b else j.a end);
 if p_thread is not null then
  t:=aqarak_internal.contact_thread(p,a,p_thread);
  select coalesce(jsonb_agg(to_jsonb(m) order by m.id),'[]') into messages from (select id,author,body,filename,media_type,created_at,read_at from aqarak_internal.re_messages where thread_id=t.id and (p_before is null or id<p_before) order by id desc limit 100) m;
 end if;
 select coalesce(jsonb_agg(to_jsonb(n)-'recipient'-'event_key' order by id desc),'[]') into events from (select * from public.aqarak_contact_events where recipient=uid order by id desc limit 100) n;
 select to_jsonb(x)-'actor_id' into pref from aqarak_internal.re_notification_preferences x where actor_id=uid;
 pref:=coalesce(pref,'{"marketing":true,"reminders":true}'::jsonb);
 select coalesce(jsonb_agg(to_jsonb(j)||case when r='manager' then jsonb_build_object('views',(select count(*) from aqarak_internal.re_campaign_views v where v.campaign_id=j.id),'clicks',(select count(*) from aqarak_internal.re_campaign_views v where v.campaign_id=j.id and clicked_at is not null)) else '{}'::jsonb end order by j.id desc),'[]') into campaigns from aqarak_internal.re_campaigns j where r='manager' or ((pref->>'marketing')::boolean and j.enabled and now()>=j.start_at and now()<j.end_at and j.audience in('all',r));
 return jsonb_build_object('actor',uid,'contacts',contacts,'threads',threads,'messages',messages,'events',events,'campaigns',campaigns,'preferences',pref);
end; $$;
create function public.aqarak_contact_write(p_action text,p_data jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c jsonb:=aqarak_internal.ws_context();p jsonb:=c->'payload';a jsonb:=c->'actor';r text:=a->>'role';uid bigint:=(a->>'id')::bigint;
 other jsonb;other_id bigint;t aqarak_internal.re_threads;out_id bigint;tid bigint;target bigint;kind text;body text;fn text;mt text;file bytea;req uuid;prior aqarak_internal.re_messages;pid bigint;cid bigint;iid bigint;d jsonb;inv aqarak_internal.re_investments;camp aqarak_internal.re_campaigns;desired text;aud text;
begin
 if r not in ('manager','employee','accountant','customer') or jsonb_typeof(p_data)<>'object' then raise exception 'Not authorized' using errcode='42501';end if;
 case p_action
 when 'thread_create' then
  other_id:=(p_data->>'other')::bigint;kind:=p_data->>'kind';
  select x into other from jsonb_array_elements(p->'accounts') x where (x->>'id')::bigint=other_id;
  if not aqarak_internal.contact_allowed(p,a,other) or (kind='support' and other->>'role'<>'manager') then raise exception 'Recipient unavailable' using errcode='42501';end if;
  pid:=nullif(p_data->>'property_id','')::bigint;cid:=nullif(p_data->>'contract_id','')::bigint;iid:=nullif(p_data->>'investment_id','')::bigint;
  if pid is not null and not exists(select 1 from jsonb_array_elements(p->'properties') x where (x->>'id')::bigint=pid and (x->>'status'='available' or (r<>'customer' and other->>'role'<>'customer'))) then raise exception 'Property unavailable' using errcode='42501';end if;
  if cid is not null then
   select x into d from aqarak_internal.re_contracts k join lateral jsonb_array_elements(p->'deals') x on (x->>'id')::bigint=k.deal_id where k.id=cid;
   if not aqarak_internal.ws_deal_visible(p,a,d) or not aqarak_internal.ws_deal_visible(p,other,d) then raise exception 'Contract unavailable' using errcode='42501';end if;
  end if;
  if iid is not null then
   select * into inv from aqarak_internal.re_investments x where x.id=iid;
   if not found or not coalesce((r in('manager','accountant') or r='employee' and inv.employee_account=uid or r='customer' and inv.customer_account=uid),false) or not coalesce((other->>'role' in('manager','accountant') or other->>'role'='employee' and inv.employee_account=other_id or other->>'role'='customer' and inv.customer_account=other_id),false) then raise exception 'Investment unavailable' using errcode='42501';end if;
  end if;
  if kind='chat' and num_nonnulls(pid,cid,iid)=0 then
   select id into out_id from aqarak_internal.re_threads j where j.kind='chat' and least(j.a,j.b)=least(uid,other_id) and greatest(j.a,j.b)=greatest(uid,other_id) and num_nonnulls(j.property_id,j.contract_id,j.investment_id)=0;
   if found then return jsonb_build_object('id',out_id);end if;
  end if;
  insert into aqarak_internal.re_threads(a,b,kind,subject,property_id,contract_id,investment_id) values(uid,other_id,kind,coalesce(p_data->>'subject',''),pid,cid,iid) returning id into out_id;
  perform aqarak_internal.contact_event(other_id,kind,out_id);
 when 'message_send' then
  perform pg_advisory_xact_lock(hashtextextended('aqarak-message:'||uid::text,0));
  tid:=(p_data->>'thread_id')::bigint;t:=aqarak_internal.contact_thread(p,a,tid);if t.state<>'open' then raise exception 'Thread closed';end if;
  req:=(p_data->>'request_id')::uuid;body:=coalesce(p_data->>'body','');fn:=p_data->>'filename';mt:=p_data->>'media_type';
  if req is null then raise exception 'Request required';end if;
  if p_data ? 'base64' then
   if length(p_data->>'base64')>1398104 or fn is null or fn~'[[:cntrl:]/]' or position(chr(92) in fn)>0 then raise exception 'Invalid attachment';end if;
   file:=decode(p_data->>'base64','base64');
   if mt='application/pdf' and substring(file from 1 for 5)<>decode('255044462d','hex') or mt='image/png' and substring(file from 1 for 8)<>decode('89504e470d0a1a0a','hex') or mt='image/jpeg' and substring(file from 1 for 3)<>decode('ffd8ff','hex') or mt='image/webp' and (substring(file from 1 for 4)<>decode('52494646','hex') or substring(file from 9 for 4)<>decode('57454250','hex')) then raise exception 'File type mismatch';end if;
   if (select count(*) from aqarak_internal.re_messages m where m.author=uid and m.blob is not null and m.created_at>=now()-interval '24 hours')>=20 then raise exception 'Daily attachment limit';end if;
  end if;
  select * into prior from aqarak_internal.re_messages m where m.request_id=req;
  if found then if prior.thread_id<>tid or prior.author<>uid or prior.body<>body or prior.filename is distinct from fn or prior.media_type is distinct from mt or prior.blob is distinct from file then raise exception 'Request ID reused';end if;return jsonb_build_object('id',prior.id);end if;
  if (select count(*) from aqarak_internal.re_messages m where m.author=uid and m.created_at>=now()-interval '1 minute')>=30 then raise exception 'Message rate limit';end if;
  insert into aqarak_internal.re_messages(thread_id,author,request_id,body,filename,media_type,blob) values(tid,uid,req,body,fn,mt,file) returning id into out_id;
  perform aqarak_internal.contact_event(case when t.a=uid then t.b else t.a end,'message',tid);
 when 'thread_read' then
  tid:=(p_data->>'id')::bigint;t:=aqarak_internal.contact_thread(p,a,tid);
  update aqarak_internal.re_messages m set read_at=now() where m.thread_id=tid and m.author<>uid and m.read_at is null and m.id<=(p_data->>'through')::bigint;
  update public.aqarak_contact_events e set read_at=now() where e.recipient=uid and e.entity_id=tid and e.kind in('message','chat','support') and e.read_at is null;out_id:=tid;
 when 'support_state' then
  tid:=(p_data->>'id')::bigint;t:=aqarak_internal.contact_thread(p,a,tid);desired:=p_data->>'state';
  if r<>'manager' or t.kind<>'support' or desired not in('open','resolved','closed') or t.state='closed' then raise exception 'Invalid ticket transition' using errcode='42501';end if;
  update aqarak_internal.re_threads set state=desired where id=tid;out_id:=tid;
  perform aqarak_internal.contact_event(case when t.a=uid then t.b else t.a end,'support',tid);
 when 'event_read' then
  out_id:=(p_data->>'id')::bigint;update public.aqarak_contact_events set read_at=now() where recipient=uid and id=out_id;
 when 'preferences' then
  insert into aqarak_internal.re_notification_preferences(actor_id,marketing,reminders) values(uid,(p_data->>'marketing')::boolean,(p_data->>'reminders')::boolean) on conflict(actor_id) do update set marketing=excluded.marketing,reminders=excluded.reminders;out_id:=uid;
 when 'campaign_save' then
  if r<>'manager' then raise exception 'Not authorized' using errcode='42501';end if;
  pid:=nullif(p_data->>'property_id','')::bigint;out_id:=nullif(p_data->>'id','')::bigint;
  if pid is not null and not exists(select 1 from jsonb_array_elements(p->'properties') x where (x->>'id')::bigint=pid) then raise exception 'Invalid property';end if;
  if out_id is null then insert into aqarak_internal.re_campaigns(title,body,property_id,start_at,end_at,audience,kind,enabled,created_by) values(p_data->>'title',p_data->>'body',pid,(p_data->>'start_at')::timestamptz,(p_data->>'end_at')::timestamptz,p_data->>'audience',p_data->>'kind',coalesce((p_data->>'enabled')::boolean,false),uid) returning id into out_id;
  else update aqarak_internal.re_campaigns set title=p_data->>'title',body=p_data->>'body',property_id=pid,start_at=(p_data->>'start_at')::timestamptz,end_at=(p_data->>'end_at')::timestamptz,audience=p_data->>'audience',kind=p_data->>'kind',enabled=(p_data->>'enabled')::boolean where id=out_id;end if;
 when 'campaign_view','campaign_click' then
  out_id:=(p_data->>'id')::bigint;select * into camp from aqarak_internal.re_campaigns where id=out_id and enabled and now()>=start_at and now()<end_at and audience in('all',r);
  if not found or r='manager' or exists(select 1 from aqarak_internal.re_notification_preferences x where x.actor_id=uid and not x.marketing) then raise exception 'Campaign unavailable' using errcode='42501';end if;
  insert into aqarak_internal.re_campaign_views(campaign_id,viewer,clicked_at) values(out_id,uid,case when p_action='campaign_click' then now() else null end) on conflict(campaign_id,viewer) do update set clicked_at=coalesce(re_campaign_views.clicked_at,excluded.clicked_at);
 else raise exception 'Invalid action';
 end case;
 return jsonb_build_object('id',out_id);
end; $$;
create function public.aqarak_contact_attachment(p_id bigint) returns jsonb language plpgsql security definer set search_path='' as $$
declare c jsonb:=aqarak_internal.ws_context();m aqarak_internal.re_messages;
begin
 select * into m from aqarak_internal.re_messages where id=p_id and blob is not null;
 if not found then raise exception 'Attachment unavailable' using errcode='42501';end if;
 perform aqarak_internal.contact_thread(c->'payload',c->'actor',m.thread_id);
 return jsonb_build_object('filename',m.filename,'media_type',m.media_type,'base64',encode(m.blob,'base64'));
end; $$;
revoke execute on function public.aqarak_contact_read(bigint,bigint),public.aqarak_contact_write(text,jsonb),public.aqarak_contact_attachment(bigint) from public,anon,authenticated;
grant execute on function public.aqarak_contact_read(bigint,bigint),public.aqarak_contact_write(text,jsonb),public.aqarak_contact_attachment(bigint) to authenticated;
commit;
