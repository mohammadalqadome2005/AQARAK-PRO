-- Private history management; no cross-account reads/deletes and no changes to existing identities.
begin;
create index if not exists re_ai_conversations_owner_idx on aqarak_internal.re_ai_conversations(actor_id,auth_id,id desc);
create index if not exists re_ai_turns_conversation_idx on aqarak_internal.re_ai_turns(conversation_id,id desc);
create function public.aqarak_ai_history_search(p_query text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare a jsonb:=aqarak_internal.ws_context()->'actor'; uid bigint:=(a->>'id')::bigint; q text:=lower(btrim(coalesce(p_query,''))); result jsonb;
begin
 if a->>'role' not in('admin','manager','employee') or auth.uid() is null then raise exception 'Not authorized' using errcode='42501';end if;
 if length(q) not between 1 and 100 then raise exception 'Search requires 1–100 characters' using errcode='22023';end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by id desc),'[]') into result from (
 select c.id,c.title,c.created_at from aqarak_internal.re_ai_conversations c
 where c.actor_id=uid and c.auth_id=auth.uid() and (strpos(lower(c.title),q)>0 or exists(select 1 from aqarak_internal.re_ai_turns t where t.conversation_id=c.id and (strpos(lower(t.question),q)>0 or strpos(lower(t.answer),q)>0))) order by c.id desc limit 100) x;
 return jsonb_build_object('conversations',result);
end;$$;
create function public.aqarak_ai_history_delete(p_id bigint) returns boolean
language plpgsql security definer set search_path='' as $$
declare a jsonb:=aqarak_internal.ws_context()->'actor';uid bigint:=(a->>'id')::bigint;
begin
 if a->>'role' not in('admin','manager','employee') or auth.uid() is null then raise exception 'Not authorized' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended('aqarak-ai-history:'||uid::text,0));
 if not exists(select 1 from aqarak_internal.re_ai_conversations c where c.id=p_id and c.actor_id=uid and c.auth_id=auth.uid()) then raise exception 'Conversation unavailable' using errcode='42501';end if;
 delete from aqarak_internal.re_ai_turns where conversation_id=p_id;
 delete from aqarak_internal.re_ai_conversations where id=p_id and actor_id=uid and auth_id=auth.uid();
 return true;
end;$$;
revoke execute on function public.aqarak_ai_history_search(text),public.aqarak_ai_history_delete(bigint) from public,anon,authenticated;
grant execute on function public.aqarak_ai_history_search(text),public.aqarak_ai_history_delete(bigint) to authenticated;
commit;
