begin;
create extension if not exists pgtap with schema extensions;
select plan(18);
\ir fixtures/p9_y03_completed_trips.sql

insert into storage.objects(bucket_id,name,owner_id) values
  ('driver-applications','d3000000-0000-4000-8000-000000000001/license.pdf','d3000000-0000-4000-8000-000000000001'),
  ('driver-applications','d3000000-0000-4000-8000-000000000001/registration.pdf','d3000000-0000-4000-8000-000000000001');

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000101","exp":4102444800}',true);
select is((public.rider_submit_driver_application('NID-12345','Amman','economy'::public.vehicle_type_code,'Toyota','Corolla','Blue','TEST-123',4::smallint,2022::smallint,'LIC-12345','d3000000-0000-4000-8000-000000000001/license.pdf','d3000000-0000-4000-8000-000000000001/registration.pdf')).approval_status,'pending','Rider submission creates canonical pending application');
select is((select role from public.users where id='d3000000-0000-4000-8000-000000000001'),'driver','application atomically promotes Rider role to Driver');
select is((select is_active from public.vehicles where driver_id='d3000000-0000-4000-8000-000000000001'),'false'::boolean,'submitted vehicle remains ineligible until Admin approval and activation');
select is((select application_details->>'driver_license_number' from public.driver_profiles where user_id='d3000000-0000-4000-8000-000000000001'),'LIC-12345','canonical application keeps required Driver details');
select is((select count(*) from public.driver_profiles where user_id='d3000000-0000-4000-8000-000000000001'),1::bigint,'submission creates exactly one Driver profile');
select ok(not has_function_privilege('anon','public.rider_submit_driver_application(text,text,public.vehicle_type_code,text,text,text,text,smallint,smallint,text,text,text)','EXECUTE'),'anonymous users cannot submit applications');
select ok(has_function_privilege('authenticated','public.rider_submit_driver_application(text,text,public.vehicle_type_code,text,text,text,text,smallint,smallint,text,text,text)','EXECUTE'),'authenticated application command is available');
select is((select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname='rider_submit_driver_application'),1::bigint,'only one public application RPC contract exists');
select has_column('public','driver_profiles','application_details','application detail evidence is held with the canonical review record');
select is((select column_default from information_schema.columns where table_schema='public' and table_name='driver_profiles' and column_name='application_details'),'''{}''::jsonb','application detail evidence defaults to an empty object');
select ok(has_function_privilege('authenticated','public.admin_list_driver_applications_with_details(text,integer,timestamptz,uuid)','EXECUTE'),'authenticated Admin contract is callable');
select ok(not has_function_privilege('anon','public.admin_list_driver_applications_with_details(text,integer,timestamptz,uuid)','EXECUTE'),'anonymous users cannot read application details');
select is((select count(*) from public.driver_profiles where user_id='d3000000-0000-4000-8000-000000000013'),0::bigint,'converted Rider cannot read another Driver profile directly');
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000020',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000020","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000120","exp":4102444800}',true);
select is((select application_details->>'driver_license_number' from public.admin_list_driver_applications_with_details('pending',50) where driver_user_id='d3000000-0000-4000-8000-000000000001'),'LIC-12345','authorized Admin reads submitted application details');
select is((select application_details->>'national_id_number' from public.admin_list_driver_applications_with_details('pending',50) where driver_user_id='d3000000-0000-4000-8000-000000000001'),'NID-12345','authorized Admin reviews national ID metadata');
select is((select application_details->>'city' from public.admin_list_driver_applications_with_details('pending',50) where driver_user_id='d3000000-0000-4000-8000-000000000001'),'Amman','authorized Admin reviews city metadata');
select lives_ok($$select public.admin_approve_driver('d3000000-0000-4000-8000-000000000001')$$,'Admin can approve the pending canonical application');
select is((select is_active from public.vehicles where driver_id='d3000000-0000-4000-8000-000000000001'),'true'::boolean,'approval makes the submitted vehicle eligible');
reset role;
select * from finish();
rollback;
