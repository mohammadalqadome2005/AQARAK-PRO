do $migration$
declare f record; old_def text; new_def text; changed int:=0;
begin
for f in select p.oid,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace where (n.nspname='aqarak_internal' and p.proname in ('commit_legacy_checked','link_confirmed_customer')) or (n.nspname='public' and p.proname='aqarak_demo_register') loop
old_def:=pg_get_functiondef(f.oid);
if f.proname='commit_legacy_checked' then
 new_def:=replace(old_def, 'a->>''password'' is distinct from ''demo123'' or ', 'a ? ''password'' or ');
else
 new_def:=replace(old_def, ',''password'',''demo123''', '');
end if;
if old_def=new_def then raise exception 'Expected legacy marker not found in %',f.proname; end if;
execute new_def;
changed:=changed+1;
end loop;
if changed<>3 then raise exception 'Unexpected function count %',changed; end if;
end $migration$;
update aqarak_internal.demo_state s set payload=jsonb_set(payload,'{accounts}',(select coalesce(jsonb_agg(a-'password' order by ord),'[]'::jsonb) from jsonb_array_elements(s.payload->'accounts') with ordinality t(a,ord))),revision=revision+1,updated_at=now() where exists(select 1 from jsonb_array_elements(s.payload->'accounts') a where a ? 'password');
