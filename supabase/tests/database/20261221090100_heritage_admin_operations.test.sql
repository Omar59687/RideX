begin;
create extension if not exists pgtap with schema extensions;
select plan(17);
\ir fixtures/p9_y03_completed_trips.sql

insert into public.driver_availability(driver_id,state,vehicle_id)
values ('d3000000-0000-4000-8000-000000000011','available','d3100000-0000-4000-8000-000000000011'),
       ('d3000000-0000-4000-8000-000000000012','available','d3100000-0000-4000-8000-000000000012')
on conflict(driver_id) do update set state=excluded.state,vehicle_id=excluded.vehicle_id;

insert into public.driver_locations(driver_id,sequence,latitude,longitude,accuracy_meters,recorded_at,received_at)
values ('d3000000-0000-4000-8000-000000000011',1,31.95,35.93,10,now(),now()),
       ('d3000000-0000-4000-8000-000000000012',1,31.96,35.94,10,now()-interval '65 seconds',now()-interval '65 seconds');

select ok(not has_function_privilege('anon','public.admin_operations_snapshot(boolean)','execute'),'anon has no execute grant');
select ok(not has_function_privilege('service_role','public.admin_operations_snapshot(boolean)','execute'),'service role has no execute grant');
select ok(has_function_privilege('authenticated','public.admin_operations_snapshot(boolean)','execute'),'authenticated role can call guarded function');
set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000020',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000020","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000120","exp":4102444800}',true);

select is(public.admin_operations_snapshot()->'counts'->>'active','0','completed and cancelled trips are not active');
select is(public.admin_operations_snapshot()->'counts'->>'completed','3','cancelled trip excluded from completed');
select is(public.admin_operations_snapshot()->'counts'->>'available','2','availability comes from canonical state');
select is(public.admin_operations_snapshot()->'counts'->>'online','1','stale GPS does not count online');
select is(public.admin_operations_snapshot()->'drivers','null'::jsonb,'dashboard omits Driver rows');
select is(public.admin_operations_snapshot(true)->'drivers'->0->>'gps','fresh','fresh fix is classified');
select is(public.admin_operations_snapshot(true)->'drivers'->1->'position','null'::jsonb,'stale fix has no coordinate payload');
select ok(not ((public.admin_operations_snapshot(true)->'drivers'->0) ?| array['name','email','phone','heading_degrees','trip_id']),
  'driver projection omits contact and unrelated location data');
select is((select sum(value::int)::int from jsonb_array_elements_text(public.admin_operations_snapshot()->'week')) ,3,
  'Jordan week buckets reconcile to completed fixtures');
select throws_ok($$select public.admin_operations_snapshot(null)$$,'22023','Operations flag required.','null request rejected');

select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000101","exp":4102444800}',true);
select throws_ok($$select public.admin_operations_snapshot(true)$$,'42501','Only a non-blocked Admin can manage Drivers.','Rider cannot read operations');
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000011',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000011","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000111","exp":4102444800}',true);
select throws_ok($$select public.admin_operations_snapshot(true)$$,'42501','Only a non-blocked Admin can manage Drivers.','Driver cannot read operations');
reset role;
update public.users set is_blocked = true where id = 'd3000000-0000-4000-8000-000000000020';
set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000020',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000020","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000120","exp":4102444800}',true);
select throws_ok($$select public.admin_operations_snapshot()$$,'42501','Active authenticated session required.','blocked Admin cannot read snapshot');
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000020","role":"authenticated","exp":4102444800}',true);
select throws_ok($$select public.admin_operations_snapshot()$$,'42501','Active authenticated session required.','missing SDK session cannot read snapshot');
reset role;
select * from finish();
rollback;
