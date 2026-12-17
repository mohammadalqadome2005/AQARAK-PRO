-- Direct encrypted WebRTC signaling, no media recording or stored media.
begin;
create table aqarak_internal.re_calls(
 id bigint generated always as identity primary key,thread_id bigint not null references aqarak_internal.re_threads(id),
 caller bigint not null,callee bigint not null,mode text not null check(mode in('audio','video')),
 state text not null default 'ringing' check(state in('ringing','accepted','rejected','ended')),
 offer text check(length(offer)<=32768),answer text check(length(answer)<=32768),
 started_at timestamptz not null default now(),accepted_at timestamptz,ended_at timestamptz,check(caller<>callee)
);
alter table aqarak_internal.re_calls enable row level security;
revoke all on aqarak_internal.re_calls from public,anon,authenticated;
create function public.aqarak_call_read() returns jsonb language plpgsql security definer set search_path='' as $$
declare c jsonb:=aqarak_internal.ws_context();p jsonb:=c->'payload';a jsonb:=c->'actor';uid bigint:=(a->>'id')::bigint;result jsonb;
begin
 if a->>'role' not in('manager','employee','accountant','customer') then raise exception 'Not authorized' using errcode='42501';end if;
 -- Expired or ended calls retain metadata only, not SDP/network addresses.
 update aqarak_internal.re_calls set state='ended',ended_at=now(),offer=null,answer=null where uid in(caller,callee) and ((state='ringing' and started_at<now()-interval '90 seconds') or (state='accepted' and accepted_at<now()-interval '2 hours'));
 select coalesce(jsonb_agg(to_jsonb(x) order by x.id desc),'[]') into result from (select j.* from aqarak_internal.re_calls j where uid in(j.caller,j.callee) and exists(select 1 from jsonb_array_elements(p->'accounts') b where (b->>'id')::bigint=case when j.caller=uid then j.callee else j.caller end and aqarak_internal.contact_allowed(p,a,b)) order by j.id desc limit 50) x;
 return result;
end; $$;
create function public.aqarak_call_write(p_action text,p_data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare c jsonb:=aqarak_internal.ws_context();p jsonb:=c->'payload';a jsonb:=c->'actor';uid bigint:=(a->>'id')::bigint;t aqarak_internal.re_threads;j aqarak_internal.re_calls;tid bigint;other bigint;out_id bigint;sdp text;desired text;
begin
 if a->>'role' not in('manager','employee','accountant','customer') then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='start' then
  tid:=(p_data->>'thread_id')::bigint;t:=aqarak_internal.contact_thread(p,a,tid);
  if t.kind<>'chat' or t.state<>'open' then raise exception 'Call requires open chat';end if;
  other:=case when t.a=uid then t.b else t.a end;
  perform pg_advisory_xact_lock(hashtextextended('aqarak-call:'||least(uid,other)::text,0));perform pg_advisory_xact_lock(hashtextextended('aqarak-call:'||greatest(uid,other)::text,0));
  perform public.aqarak_call_read();
  if exists(select 1 from aqarak_internal.re_calls x where x.state in('ringing','accepted') and (uid in(x.caller,x.callee) or other in(x.caller,x.callee))) then raise exception 'Participant busy';end if;
  sdp:=p_data->>'offer';if sdp is null or left(sdp,3)<>'v=0' then raise exception 'Invalid offer';end if;
  insert into aqarak_internal.re_calls(thread_id,caller,callee,mode,offer) values(tid,uid,other,p_data->>'mode',sdp) returning id into out_id;
  perform aqarak_internal.contact_event(other,'incoming_call',out_id);
 else
  out_id:=(p_data->>'id')::bigint;
  select * into j from aqarak_internal.re_calls x where x.id=out_id and uid in(x.caller,x.callee) for update;
  if not found then raise exception 'Call unavailable' using errcode='42501';end if;
  t:=aqarak_internal.contact_thread(p,a,j.thread_id);other:=case when j.caller=uid then j.callee else j.caller end;
  if p_action='accept' and uid=j.callee and j.state='ringing' and j.started_at>=now()-interval '90 seconds' then
   sdp:=p_data->>'answer';if sdp is null or left(sdp,3)<>'v=0' then raise exception 'Invalid answer';end if;
   update aqarak_internal.re_calls set state='accepted',answer=sdp,accepted_at=now() where id=out_id;
   perform aqarak_internal.contact_event(other,'call_accepted',out_id);
  elsif (p_action='reject' and uid=j.callee and j.state='ringing') or (p_action='end' and j.state in('ringing','accepted')) then
   desired:=case when p_action='reject' then 'rejected' else 'ended' end;
   update aqarak_internal.re_calls set state=desired,ended_at=now(),offer=null,answer=null where id=out_id;
   perform aqarak_internal.contact_event(other,'call_'||desired,out_id);
  else raise exception 'Invalid call state or role' using errcode='42501';end if;
 end if;
 return jsonb_build_object('id',out_id);
end; $$;
revoke execute on function public.aqarak_call_read(),public.aqarak_call_write(text,jsonb) from public,anon,authenticated;
grant execute on function public.aqarak_call_read(),public.aqarak_call_write(text,jsonb) to authenticated;
commit;
