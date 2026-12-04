begin;
create extension if not exists pgtap with schema extensions;
select plan(34);
\ir fixtures/p9_y03_completed_trips.sql

insert into auth.users(instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,email_change,email_change_token_new,recovery_token)
values ('00000000-0000-0000-0000-000000000000','d3000000-0000-4000-8000-000000000013','authenticated','authenticated','pending-y05@example.test','',now(),'{}','{"display_name":"Pending Y05"}',now(),now(),'','','','');
update public.users set role='driver' where id='d3000000-0000-4000-8000-000000000013';
delete from public.rider_profiles where user_id='d3000000-0000-4000-8000-000000000013';
insert into public.driver_profiles(user_id,approval_status) values ('d3000000-0000-4000-8000-000000000013','pending');
insert into auth.sessions(id,user_id) values ('d3000000-0000-4000-8000-000000000113','d3000000-0000-4000-8000-000000000013');
update public.booking_requests set payment_method='card' where id='d3210000-0000-4000-8000-000000000002';
insert into public.payments(id,booking_request_id,rider_id,method,fare_quote_id,authorized_amount_fils,final_amount_fils,cash_status,card_status,card_brand,card_last_four,provider_name)
values
 ('d3400000-0000-4000-8000-000000000001','d3210000-0000-4000-8000-000000000001','d3000000-0000-4000-8000-000000000001','cash','d3220000-0000-4000-8000-000000000001',1000,1000,'cashSelected',null,null,null,null),
 ('d3400000-0000-4000-8000-000000000002','d3210000-0000-4000-8000-000000000002','d3000000-0000-4000-8000-000000000002','card','d3220000-0000-4000-8000-000000000002',1000,1000,null,'cardPaymentPending','visa','4242','private-provider');
create temporary table trip_snapshot as
select count(*) as row_count, md5(string_agg(id::text||':'||version::text,',' order by id)) as digest
from public.trips;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000020',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000020","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000120","exp":4102444800}',true);
select is((select count(*) from public.admin_list_driver_applications('pending',50)),1::bigint,'Admin can list pending Driver applications');
select is((select driver_user_id from public.admin_get_driver_application('d3000000-0000-4000-8000-000000000013')),'d3000000-0000-4000-8000-000000000013'::uuid,'Admin can retrieve exact application');
select is((public.admin_decide_driver_application('d3000000-0000-4000-8000-000000000013',1,'approve')).approval_status,'approved','Admin approval persists');
select throws_ok($$select public.admin_decide_driver_application('d3000000-0000-4000-8000-000000000013',1,'reject','stale')$$,'40001','Driver application version is stale.','stale decision cannot overwrite approval');
select throws_ok($$select public.admin_decide_driver_application('d3000000-0000-4000-8000-000000000013',2,'bad',null)$$,'22023','Driver decision must be approve or reject.','unsupported transition is rejected');
select throws_ok($$select * from public.admin_get_driver_application('d3000000-0000-4000-8000-000000000099')$$,'P0002','Driver application was not found.','missing application is rejected');
select is((select count(*) from public.admin_list_trips(1)),1::bigint,'Admin Trip listing is bounded');
select is((select trip_id from public.admin_get_trip('d3300000-0000-4000-8000-000000000001')),'d3300000-0000-4000-8000-000000000001'::uuid,'Admin can read exact canonical Trip');
select is((select trip_id from public.admin_list_trips(1,(select created_at from public.trips where id='d3300000-0000-4000-8000-000000000004'),'d3300000-0000-4000-8000-000000000004')),'d3300000-0000-4000-8000-000000000003'::uuid,'cursor pagination advances deterministically after the first page');
select ok(not ((select to_jsonb(t) from public.admin_get_trip('d3300000-0000-4000-8000-000000000001') t) ?| array['pickup','destination','current_fare_fils','original_fare_fils','payment_method']),'Trip projection omits route and fare details');
select throws_ok($$select * from public.admin_list_trips(101)$$,'22023','Trip page request is invalid.','Trip limit is capped');
select throws_ok($$select * from public.admin_list_driver_applications(null,20)$$,'22023','Driver application page request is invalid.','null status is rejected');
select ok(not has_function_privilege('anon','public.admin_decide_driver_application(uuid,integer,text,text)','EXECUTE'),'anon cannot execute decision RPC');
select ok(has_function_privilege('authenticated','public.admin_recent_cash_payments()','EXECUTE'),'authenticated role can call guarded Cash RPC');
select ok(not ((select proargnames from pg_proc where oid='public.admin_recent_cash_payments()'::regprocedure) && array['card_status','card_brand','card_last_four','provider_name']),'Cash RPC signature omits sensitive fields');
select is((select count(*) from public.admin_recent_cash_payments()),1::bigint,'Admin sees only Cash payments');
select is((select cash_status::text from public.admin_recent_cash_payments()),'cashSelected','Cash selection remains distinct from payment completion');
select is((select payment_id from public.admin_recent_cash_payments()),'d3400000-0000-4000-8000-000000000001'::uuid,'Card record is excluded from Cash projection');
select ok(not ((select to_jsonb(p) from public.admin_recent_cash_payments() p) ?| array['card_status','card_brand','card_last_four','provider_name']),'Cash projection excludes Card and provider fields');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000101","exp":4102444800}',true);
select throws_ok($$select * from public.admin_list_trips(5)$$,'42501','Only a non-blocked Admin can manage Drivers.','Rider cannot view Admin Trips');
select throws_ok($$select * from public.admin_recent_cash_payments()$$,'42501','Only a non-blocked Admin can manage Drivers.','Rider cannot view Admin Cash');
select throws_ok($$select public.admin_decide_driver_application('d3000000-0000-4000-8000-000000000013',2,'reject','not admin')$$,'42501','Only a non-blocked Admin can manage Drivers.','Rider cannot decide Driver application');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000011',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000011","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000111","exp":4102444800}',true);
select throws_ok($$select public.admin_decide_driver_application('d3000000-0000-4000-8000-000000000013',2,'reject','not admin')$$,'42501','Only a non-blocked Admin can manage Drivers.','Driver cannot decide Driver application');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000030',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000030","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000130","exp":4102444800}',true);
select throws_ok($$select * from public.admin_list_trips(5)$$,'42501','Active authenticated session required.','blocked account cannot view Admin Trips');
select throws_ok($$select * from public.admin_recent_cash_payments()$$,'42501','Active authenticated session required.','blocked account cannot view Admin Cash');
select throws_ok($$select public.admin_decide_driver_application('d3000000-0000-4000-8000-000000000013',2,'reject','blocked')$$,'42501','Active authenticated session required.','blocked account cannot decide Driver application');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000020',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000020","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000120","exp":1}',true);
select throws_ok($$select * from public.admin_list_trips(5)$$,'42501','Active authenticated session required.','expired session cannot read Admin Trips');
reset role;

select is((select approval_status from public.driver_profiles where user_id='d3000000-0000-4000-8000-000000000013'),'approved','approval remains persisted after read checks');
select is((select count(*) from public.trips),(select row_count from trip_snapshot),'Admin Trip reads preserve canonical Trip count');
select is((select md5(string_agg(id::text||':'||version::text,',' order by id)) from public.trips),(select digest from trip_snapshot),'Admin Trip reads cause no Trip version changes');
select is((select count(*) from public.audit_records where action='admin.driver_approved' and actor_user_id='d3000000-0000-4000-8000-000000000020'),1::bigint,'decision emits exactly one Admin audit event');
set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000020',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000020","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000120","exp":4102444800}',true);
select is((public.admin_decide_driver_application('d3000000-0000-4000-8000-000000000013',2,'reject','Documents incomplete')).approval_status,'rejected','Admin rejection persists');
reset role;
select is((select rejection_reason from public.driver_profiles where user_id='d3000000-0000-4000-8000-000000000013'),'Documents incomplete','rejection reason persists');
select is((select count(*) from public.audit_records where action='admin.driver_rejected' and actor_user_id='d3000000-0000-4000-8000-000000000020'),1::bigint,'rejection emits one Admin audit event');
select * from finish();
rollback;
