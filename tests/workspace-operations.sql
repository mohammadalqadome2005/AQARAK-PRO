\set ON_ERROR_STOP on
do $$ begin if current_database()<>'aqarak_expansion_test' then raise exception 'Invalid test database';end if;end $$;
\ir ../supabase/migrations/202612170003_workspace_operations.sql
set role authenticated;
select public.fixture_identity(1,'fixture_manager','manager');
select public.aqarak_workspace_write('project_edit','{"id":1,"name":"Fixture development","location":"Amman","developer":"Fixture developer","description":"Project description"}');
select public.aqarak_expansion_write('unit_link','{"project_id":1,"property_id":11}');
select public.aqarak_workspace_write('investment_create','{"title":"Independent investment","customer_account":4,"employee_account":2,"property_id":11,"project_id":1,"commitment":200.005}');
select public.aqarak_workspace_write('investment_create','{"title":"Contract investment","customer_account":4,"contract_id":1,"project_id":1,"commitment":999}');
select public.aqarak_workspace_write('document_upload','{"contract_id":1,"filename":"fixture.pdf","media_type":"application/pdf","base64":"JVBERi0xLjQK"}');
select public.aqarak_workspace_write('contract_reschedule','{"id":2,"schedule":[{"due_date":"2026-12-01","amount":300},{"due_date":"2027-06-01","amount":300}]}');
do $$ begin
 if jsonb_array_length(public.aqarak_workspace_read()->'investments')<>2 then raise exception 'Missing investment';end if;
 if (public.aqarak_workspace_read()->'investments'->1->>'commitment')::numeric<>100.005 then raise exception 'Contract principal wrong';end if;
 if jsonb_array_length(public.aqarak_workspace_read()->'report'->'independent_investments')<>1 then raise exception 'Duplicate report ledger';end if;
 begin perform public.aqarak_workspace_write('investment_create','{"title":"wrong","customer_account":6,"contract_id":1}');raise exception 'Cross-customer investment accepted';exception when raise_exception then if sqlerrm<>'Contract ownership mismatch' then raise;end if;end;
 begin perform public.aqarak_workspace_write('contract_reschedule','{"id":1,"schedule":[]}');raise exception 'Paid contract edited';exception when raise_exception then if sqlerrm<>'Only unpaid non-archived contracts can be rescheduled' then raise;end if;end;
end $$;
select public.fixture_identity(3,'fixture_accountant','accountant');
select public.aqarak_workspace_write('investment_payment','{"investment_id":1,"request_id":"00000000-0000-4000-8000-000000000011","amount":20.123}');
do $$ begin
 if public.aqarak_workspace_write('investment_payment','{"investment_id":1,"request_id":"00000000-0000-4000-8000-000000000011","amount":20.123}')->>'replayed'<>'true' then raise exception 'Investment duplicate not prevented';end if;
 begin perform public.aqarak_workspace_write('investment_payment','{"investment_id":1,"request_id":"00000000-0000-4000-8000-000000000012","amount":181}');raise exception 'Overpayment accepted';exception when raise_exception then if sqlerrm<>'Amount exceeds outstanding balance' then raise;end if;end;
 begin perform public.aqarak_workspace_write('investment_payment','{"investment_id":2,"request_id":"00000000-0000-4000-8000-000000000013","amount":1}');raise exception 'Double ledger accepted';exception when raise_exception then if sqlerrm<>'Use contract installments; duplicate ledger prohibited' then raise;end if;end;
end $$;
select public.fixture_identity(4,'fixture_customer','customer');
select public.aqarak_workspace_write('reservation_create','{"property_id":11,"note":"Request units"}');
do $$ begin
 if jsonb_array_length(public.aqarak_workspace_read()->'investments')<>2 then raise exception 'Customer investment missing';end if;
 if public.aqarak_workspace_document(1)->>'base64'<>'JVBERi0xLjQK' then raise exception 'Document bytes wrong';end if;
end $$;
select public.fixture_identity(6,'fixture_other','customer');
select public.aqarak_workspace_write('reservation_create','{"property_id":11,"note":"Second request"}');
do $$ begin
 if jsonb_array_length(public.aqarak_workspace_read()->'investments')<>0 then raise exception 'Customer portfolio leaked';end if;
 if jsonb_array_length(public.aqarak_workspace_read()->'documents')<>0 then raise exception 'Document metadata leaked';end if;
 begin perform public.aqarak_workspace_document(1);raise exception 'Document leaked';exception when insufficient_privilege then null;end;
end $$;
select public.fixture_identity(1,'fixture_manager','manager');
select public.aqarak_workspace_write('reservation_review','{"id":1,"status":"approved"}');
do $$ begin
 begin perform public.aqarak_workspace_write('reservation_review','{"id":2,"status":"approved"}');raise exception 'Duplicate reservation approved';exception when unique_violation then null;end;
end $$;
select public.aqarak_workspace_write('reservation_review','{"id":2,"status":"rejected"}');
select public.fixture_identity(5,'fixture_admin','admin');
do $$ begin
 begin perform public.aqarak_workspace_read();raise exception 'Admin financial records exposed';exception when insufficient_privilege then null;end;
 begin perform public.aqarak_workspace_document(1);raise exception 'Admin document exposed';exception when insufficient_privilege then null;end;
end $$;
reset role;
do $$ begin
 if (select count(*) from aqarak_internal.re_investment_receipts)<>1 then raise exception 'Duplicate investment receipt';end if;
 if (select sum(amount) from aqarak_internal.re_installments where contract_id=2)<>600 then raise exception 'Reschedule mismatch';end if;
 if not exists(select 1 from aqarak_internal.re_changes where event='contract_reschedule' and jsonb_array_length(before_data)=12) then raise exception 'Schedule history missing';end if;
 if (select revision from aqarak_internal.demo_state where id=1)<>1 then raise exception 'Legacy data modified';end if;
 if has_table_privilege('authenticated','aqarak_internal.re_documents','SELECT') then raise exception 'Document direct access';end if;
end $$;
\echo PASS operations: investments, ledger isolation, partial receipts, project reservations, document authorization, preserved schedules.
