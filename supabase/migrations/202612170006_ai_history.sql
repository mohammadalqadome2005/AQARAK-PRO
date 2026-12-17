-- Private assistant conversation history and deterministic authorized AQARAK metrics.
begin;
create table aqarak_internal.re_ai_conversations(
 id bigint generated always as identity primary key,actor_id bigint not null,auth_id uuid not null,
 title text not null check(length(title) between 1 and 100),created_at timestamptz not null default now()
);
create table aqarak_internal.re_ai_turns(
 id bigint generated always as identity primary key,conversation_id bigint not null references aqarak_internal.re_ai_conversations(id),
 question text not null check(length(question) between 1 and 5000),
 answer text not null check(length(answer) between 1 and 5000),
 source text not null check(source in('general-model','aqarak-metrics')),
 created_at timestamptz not null default now()
);
alter table aqarak_internal.re_ai_conversations enable row level security;
alter table aqarak_internal.re_ai_turns enable row level security;
revoke all on aqarak_internal.re_ai_conversations,aqarak_internal.re_ai_turns from public,anon,authenticated;
create function public.aqarak_ai_history(p_id bigint default null) returns jsonb language plpgsql security definer set search_path='' as $$
declare c jsonb:=aqarak_internal.ws_context()->'actor';uid bigint:=(c->>'id')::bigint;convs jsonb;turns jsonb:='[]';
begin
 if c->>'role' not in('admin','manager','employee') then raise exception 'Not authorized' using errcode='42501';end if;
 select coalesce(jsonb_agg(to_jsonb(v)-'actor_id'-'auth_id' order by id desc),'[]') into convs from (select * from aqarak_internal.re_ai_conversations where actor_id=uid and auth_id=auth.uid() order by id desc limit 100) v;
 if p_id is not null then
  if not exists(select 1 from aqarak_internal.re_ai_conversations x where x.id=p_id and x.actor_id=uid and x.auth_id=auth.uid()) then raise exception 'Conversation unavailable' using errcode='42501';end if;
  select coalesce(jsonb_agg(to_jsonb(v) order by id),'[]') into turns from (select id,question,answer,source,created_at from aqarak_internal.re_ai_turns where conversation_id=p_id order by id desc limit 50) v;
 end if;
 return jsonb_build_object('conversations',convs,'turns',turns);
end; $$;
create function public.aqarak_ai_history_save(p_id bigint,p_question text,p_answer text,p_source text) returns bigint language plpgsql security definer set search_path='' as $$
declare c jsonb:=aqarak_internal.ws_context()->'actor';uid bigint:=(c->>'id')::bigint;cid bigint:=p_id;
begin
 if c->>'role' not in('admin','manager','employee') then raise exception 'Not authorized' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('aqarak-ai-history:'||uid::text,0));
 if cid is null then
  if (select count(*) from aqarak_internal.re_ai_conversations where actor_id=uid and auth_id=auth.uid())>=100 then raise exception 'Conversation storage limit';end if;
  insert into aqarak_internal.re_ai_conversations(actor_id,auth_id,title) values(uid,auth.uid(),left(p_question,100)) returning id into cid;
 else
  if not exists(select 1 from aqarak_internal.re_ai_conversations x where x.id=cid and x.actor_id=uid and x.auth_id=auth.uid()) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 end if;
 if (select count(*) from aqarak_internal.re_ai_turns where conversation_id=cid)>=100 then raise exception 'Conversation length limit';end if;
 insert into aqarak_internal.re_ai_turns(conversation_id,question,answer,source) values(cid,p_question,p_answer,p_source);
 return cid;
end; $$;
create function public.aqarak_ai_metrics() returns jsonb language plpgsql security definer set search_path='' as $$
declare ctx jsonb:=aqarak_internal.ws_context();p jsonb:=ctx->'payload';a jsonb:=ctx->'actor';r text:=a->>'role';w jsonb;report jsonb;metrics jsonb;props jsonb;
begin
 if r not in('admin','manager','employee') then raise exception 'Not authorized' using errcode='42501';end if;
 select coalesce(jsonb_object_agg(s,n),'{}') into props from (select x->>'status' s,count(*) n from jsonb_array_elements(p->'properties') x where r<>'employee' or x->>'status'='available' or x->>'employee_id'=a->>'id' group by x->>'status') q;
 metrics:=jsonb_build_object('inventory_by_status',props,'source','AQARAK database; current authorized records');
 if r='admin' then return metrics;end if;
 w:=public.aqarak_workspace_read();report:=w->'report';
 return metrics||jsonb_build_object('contracts',jsonb_array_length(report->'contracts'),'independent_investments',jsonb_array_length(report->'independent_investments'),'contract_commitment',(select coalesce(sum((x->>'total')::numeric),0) from jsonb_array_elements(report->'contracts') x),'contract_collected',(select coalesce(sum((i->>'paid')::numeric),0) from jsonb_array_elements(report->'contracts') x cross join lateral jsonb_array_elements(x->'installments') i),'independent_commitment',(select coalesce(sum((x->>'commitment')::numeric),0) from jsonb_array_elements(report->'independent_investments') x where x->>'status'<>'cancelled'),'independent_collected',(select coalesce(sum((x->>'paid')::numeric),0) from jsonb_array_elements(report->'independent_investments') x where x->>'status'<>'cancelled'));
end; $$;
revoke execute on function public.aqarak_ai_history(bigint),public.aqarak_ai_history_save(bigint,text,text,text),public.aqarak_ai_metrics() from public,anon,authenticated;
grant execute on function public.aqarak_ai_history(bigint),public.aqarak_ai_history_save(bigint,text,text,text),public.aqarak_ai_metrics() to authenticated;
commit;
