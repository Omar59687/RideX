begin;
create extension if not exists pgtap with schema extensions;
select no_plan();
\ir fixtures/p9_y03_completed_trips.sql

insert into public.payments(id,booking_request_id,trip_id,rider_id,method,fare_quote_id,
  authorized_amount_fils,final_amount_fils,cash_status) values
 ('d3400000-0000-4000-8000-000000000001','d3210000-0000-4000-8000-000000000001','d3300000-0000-4000-8000-000000000001','d3000000-0000-4000-8000-000000000001','cash','d3220000-0000-4000-8000-000000000001',1000,1000,'cashSelected'),
 ('d3400000-0000-4000-8000-000000000002','d3210000-0000-4000-8000-000000000002','d3300000-0000-4000-8000-000000000002','d3000000-0000-4000-8000-000000000002','cash','d3220000-0000-4000-8000-000000000002',1000,1000,'cashSelected');

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000101","exp":4102444800}',true);
select lives_ok($$select public.user_create_help_request('trip','Late pickup','Please review my trip.','normal','d3300000-0000-4000-8000-000000000001',null,'rider-key-1')$$,'Rider submits a linked HelpRequest');
select is((select status::text from public.help_requests where idempotency_key='rider-key-1'),'open','new request has server-owned open status');
select is((select requester_user_id from public.help_requests where idempotency_key='rider-key-1'),auth.uid(),'request owner is derived from authenticated session');
select lives_ok($$select public.user_create_help_request(' trip ',' Late pickup ',' Please review my trip. ','normal','d3300000-0000-4000-8000-000000000001',null,' rider-key-1 ')$$,'identical normalized idempotency retry returns existing request');
select throws_ok($$select public.user_create_help_request('trip','Changed subject','Please review my trip.','normal','d3300000-0000-4000-8000-000000000001',null,'rider-key-1')$$,'PT409','help_request_idempotency_conflict','idempotency key cannot substitute a different payload');
reset role;
select is((select count(*) from public.audit_records where action='help_request.created'),1::bigint,'idempotent retry and conflict add no creation audit records');
set local role authenticated;
select lives_ok($$select public.user_create_help_request('account','Account question','Please update my account.','low',null,null,'rider-key-2')$$,'second Rider request is persisted');
select throws_ok($$select public.user_create_help_request('unknown','Subject','Message','normal',null,null,'bad-category')$$,'22023','HelpRequest fields are invalid.','invalid category is rejected');
select throws_ok($$select public.user_create_help_request('other',repeat('x',161),'Message','normal',null,null,'bad-subject')$$,'22023','HelpRequest fields are invalid.','overlong subject is rejected');
select throws_ok($$select public.user_create_help_request('other','Subject',repeat('x',4001),'normal',null,null,'bad-message')$$,'22023','HelpRequest fields are invalid.','overlong message is rejected');
select throws_ok($$select public.user_create_help_request('other','Subject','Message','not-a-priority'::public.help_request_priority,null,null,'bad-priority')$$,'22P02',null,'invalid priority is rejected');
select throws_ok($$select public.user_create_help_request('other',' ','Message','normal',null,null,'blank-subject')$$,'22023','HelpRequest fields are invalid.','blank subject is rejected');
select throws_ok($$select public.user_create_help_request('other','Subject','Message','normal',null,null,'   ')$$,'22023','HelpRequest fields are invalid.','blank idempotency key is rejected');
select throws_ok($$select public.user_create_help_request('trip','Other Rider trip','Message','normal','d3300000-0000-4000-8000-000000000002',null,'foreign-trip')$$,'42501','Help request Trip must belong to the requester.','cross-user Trip reference is denied');
select throws_ok($$select public.user_create_help_request('payment','Foreign Payment','Message','normal',null,'d3400000-0000-4000-8000-000000000002','foreign-payment')$$,'42501','Help request Payment must belong to the requester.','cross-user Payment reference is denied');
select throws_ok($$select public.user_create_help_request('payment','Mismatched Payment','Message','normal','d3300000-0000-4000-8000-000000000003','d3400000-0000-4000-8000-000000000001','mismatch')$$,'22023','Help request Payment must match its Trip.','Payment and Trip mismatch is denied');
select is((select count(*) from public.user_list_help_requests(1)),1::bigint,'list returns no more than requested page size');
select is((select count(*) from public.user_list_help_requests(1,
  (select created_at from public.user_list_help_requests(1)),
  (select id from public.user_list_help_requests(1)))),1::bigint,'cursor returns the next bounded page');
select throws_ok($$select * from public.user_list_help_requests(101)$$,'22023','HelpRequest page request is invalid.','page limit is bounded');
select throws_ok($$select * from public.user_list_help_requests(20,now(),null)$$,'22023','HelpRequest page request is invalid.','partial cursor is rejected');
select is((select count(*) from public.user_list_help_requests(20)),2::bigint,'Rider sees only own requests');
select throws_ok($$select * from public.user_get_help_request((select id from public.help_requests where idempotency_key='driver-key-1'))$$,'42501','HelpRequest is unavailable to this user.','cross-user exact read is denied');
select throws_ok($$insert into public.help_requests(requester_user_id,category_code,subject,message) values(auth.uid(),'other','Direct','Denied')$$,'42501',null,'direct request insert is denied');
select throws_ok($$update public.help_requests set status='resolved'$$,'42501',null,'requester cannot mutate status or admin fields');
select throws_ok($$delete from public.help_requests$$,'42501',null,'requester cannot delete requests');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000011',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000011","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000111","exp":4102444800}',true);
select lives_ok($$select public.user_create_help_request('safety','Driver safety','Please review this trip.','high','d3300000-0000-4000-8000-000000000001',null,'driver-key-1')$$,'Driver submits request for own Trip');
select throws_ok($$select public.user_create_help_request('payment','Driver payment','Message','normal',null,'d3400000-0000-4000-8000-000000000001','driver-payment')$$,'42501','Help request Payment must belong to the requester.','Driver cannot reference Rider Payment');
select is((select count(*) from public.user_list_help_requests(20)),1::bigint,'Driver sees only own request');
select is((select status::text from public.user_get_help_request((select id from public.help_requests where idempotency_key='driver-key-1'))),'open','Driver exact detail returns persisted status');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000002',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000002","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000102","exp":4102444800}',true);
select is((select count(*) from public.user_list_help_requests(20)),0::bigint,'other Rider list is empty');
select throws_ok($$select * from public.user_get_help_request((select id from public.help_requests where idempotency_key='rider-key-1'))$$,'42501','HelpRequest is unavailable to this user.','another Rider cannot retrieve exact detail');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000020',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000020","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000120","exp":4102444800}',true);
select is((select count(*) from public.user_list_help_requests(20)),3::bigint,'Admin retains authorized all-request moderation read');
select lives_ok($$select public.admin_assign_help_request((select id from public.help_requests where idempotency_key='rider-key-1'),1,'d3000000-0000-4000-8000-000000000020')$$,'Admin assignment transition persists');
select throws_ok($$select public.admin_resolve_help_request((select id from public.help_requests where idempotency_key='rider-key-1'),1,'Resolved')$$,'40001','Help request version is stale.','stale Admin version is rejected');
select lives_ok($$select public.admin_resolve_help_request((select id from public.help_requests where idempotency_key='rider-key-1'),2,'Reviewed and resolved.')$$,'Admin resolution transition persists');
select is((select status::text from public.user_get_help_request((select id from public.help_requests where idempotency_key='rider-key-1'))),'resolved','Admin can read persisted terminal status');
select throws_ok($$select public.admin_assign_help_request((select id from public.help_requests where idempotency_key='rider-key-1'),3,'d3000000-0000-4000-8000-000000000020')$$,'55000','Only open HelpRequests can be assigned.','resolved request cannot be reopened');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000101","exp":4102444800}',true);
select is((select status::text from public.user_get_help_request((select id from public.help_requests where idempotency_key='rider-key-1'))),'resolved','requester reads Admin-persisted status after transition');
reset role;
select is((select count(*) from public.audit_records where action='help_request.created'),3::bigint,'only three first submissions emitted creation audit');
select is((select count(*) from public.audit_records where action in ('help_request.assigned','help_request.resolved')),2::bigint,'Admin transitions retain audit records');
set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000101","exp":1}',true);
select throws_ok($$select public.user_list_help_requests(20)$$,'42501','Active authenticated session required.','expired session cannot read requests');
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000199","exp":4102444800}',true);
select throws_ok($$select public.user_list_help_requests(20)$$,'42501','Active authenticated session required.','revoked session cannot read requests');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000030',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000030","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000130","exp":4102444800}',true);
select throws_ok($$select public.user_create_help_request('other','Blocked','No access.','normal',null,null,'blocked')$$,'42501','Active non-blocked Rider or Driver session required.','blocked submission is denied');
select is((select count(*) from public.help_requests),0::bigint,'blocked user cannot read request content');
reset role;

set local role anon;
select throws_ok($$select public.user_create_help_request('other','Anonymous','No access.','normal')$$,'42501',null,'anonymous submission is denied');
select throws_ok($$select * from public.user_list_help_requests()$$,'42501',null,'anonymous list is denied');
select throws_ok($$select * from public.user_get_help_request('d3300000-0000-4000-8000-000000000001')$$,'42501',null,'anonymous detail is denied');
reset role;

select ok(not has_table_privilege('authenticated','public.help_requests','INSERT,UPDATE,DELETE'),'authenticated has no direct write privileges');
select ok(has_function_privilege('authenticated','public.user_list_help_requests(integer,timestamptz,uuid)','EXECUTE'),'authenticated can execute guarded list RPC');
select ok(has_function_privilege('authenticated','public.user_get_help_request(uuid)','EXECUTE'),'authenticated can execute guarded detail RPC');
select ok(not has_function_privilege('anon','public.user_create_help_request(text,text,text,public.help_request_priority,uuid,uuid,text)','EXECUTE'),'anonymous cannot execute create RPC');
select * from finish();
rollback;
