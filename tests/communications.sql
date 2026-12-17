\set ON_ERROR_STOP on
do $$ begin if current_database()<>'aqarak_expansion_test' then raise exception 'Fixture only';end if;end $$;
\ir ../supabase/migrations/202612170004_communications.sql
set role authenticated;
select public.fixture_identity(4,'fixture_customer','customer');
select public.aqarak_contact_write('thread_create','{"other":2,"kind":"chat","subject":"Fixture enquiry","contract_id":1}');
select public.aqarak_contact_write('message_send','{"thread_id":1,"request_id":"00000000-0000-4000-8000-000000000021","body":"Hello from client"}');
select public.aqarak_contact_write('message_send','{"thread_id":1,"request_id":"00000000-0000-4000-8000-000000000022","filename":"test.pdf","media_type":"application/pdf","base64":"JVBERi0xLjQK"}');
select public.aqarak_contact_write('thread_create','{"other":1,"kind":"support","subject":"Fixture ticket"}');
do $$ begin
 if (public.aqarak_contact_read(1,null)->'messages'->0->>'body')<>'Hello from client' then raise exception 'Message missing';end if;
 if public.aqarak_contact_write('message_send','{"thread_id":1,"request_id":"00000000-0000-4000-8000-000000000021","body":"Hello from client"}')->>'id'<>'1' then raise exception 'Message not idempotent';end if;
 begin perform public.aqarak_contact_write('thread_create','{"other":6,"kind":"chat"}');raise exception 'Customer-to-customer access';exception when insufficient_privilege then null;end;
end $$;
select public.fixture_identity(2,'fixture_employee','employee');
do $$ begin
 if public.aqarak_contact_attachment(2)->>'base64'<>'JVBERi0xLjQK' then raise exception 'Attachment content wrong';end if;
 if (public.aqarak_contact_read(null,null)->'threads'->0->>'unread')::int<>2 then raise exception 'Unread count wrong';end if;
 if (select count(*) from public.aqarak_contact_events where kind='message')<>2 then raise exception 'Notifications absent';end if;
end $$;
select public.aqarak_contact_write('thread_read','{"id":1,"through":2}');
select public.aqarak_contact_write('message_send','{"thread_id":1,"request_id":"00000000-0000-4000-8000-000000000023","body":"Employee reply"}');
select public.fixture_identity(6,'fixture_other','customer');
do $$ begin
 if jsonb_array_length(public.aqarak_contact_read(null,null)->'threads')<>0 then raise exception 'Private threads leaked';end if;
 if (select count(*) from public.aqarak_contact_events)<>0 then raise exception 'Events leaked';end if;
 begin perform public.aqarak_contact_attachment(2);raise exception 'Attachment leaked';exception when insufficient_privilege then null;end;
 begin perform public.aqarak_contact_write('message_send','{"thread_id":1,"request_id":"00000000-0000-4000-8000-000000000029","body":"Injected"}');raise exception 'Thread injection';exception when insufficient_privilege then null;end;
end $$;
select public.fixture_identity(1,'fixture_manager','manager');
select public.aqarak_contact_write('support_state','{"id":2,"state":"resolved"}');
select public.aqarak_contact_write('campaign_save',jsonb_build_object('title','Fixture offer','body','Fixture description','property_id',11,'start_at',now()-interval '1 day','end_at',now()+interval '1 day','audience','customer','kind','offer','enabled',true));
select public.fixture_identity(4,'fixture_customer','customer');
do $$ begin
 if jsonb_array_length(public.aqarak_contact_read(null,null)->'campaigns')<>1 then raise exception 'Campaign missing';end if;
 if (public.aqarak_contact_read(1,null)->'messages'->0->>'read_at') is null then raise exception 'Read receipt missing';end if;
end $$;
select public.aqarak_contact_write('campaign_view','{"id":1}');
select public.aqarak_contact_write('campaign_click','{"id":1}');
select public.aqarak_contact_write('preferences','{"marketing":false,"reminders":true}');
do $$ begin if jsonb_array_length(public.aqarak_contact_read(null,null)->'campaigns')<>0 then raise exception 'Marketing opt-out ignored';end if;end $$;
select public.fixture_identity(5,'fixture_admin','admin');
do $$ begin
 begin perform public.aqarak_contact_read(null,null);raise exception 'Admin private communications';exception when insufficient_privilege then null;end;
 if (select count(*) from public.aqarak_contact_events)<>0 then raise exception 'Admin event leak';end if;
end $$;
reset role;
do $$ begin
 if (select count(*) from aqarak_internal.re_messages)<>3 then raise exception 'Duplicate message';end if;
 if (select count(*) from aqarak_internal.re_campaign_views where clicked_at is not null)<>1 then raise exception 'Click count wrong';end if;
 if (select revision from aqarak_internal.demo_state where id=1)<>1 then raise exception 'Legacy state changed';end if;
end $$;
\echo PASS communication, participant and attachment isolation, read receipts, support and campaigns.
