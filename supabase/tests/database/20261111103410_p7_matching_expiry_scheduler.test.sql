begin;
create extension if not exists pgtap with schema extensions;
set local search_path = extensions, public;
select no_plan();
\ir ../fixtures/p7_a04_matching.sql
select set_config('request.jwt.claims','{"role":"service_role"}',true); set local role service_role;
select is(public.backend_expire_due_booking_matches(25),0,'no due work returns zero');
reset role;
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select throws_ok($$select public.backend_expire_due_booking_matches(25)$$,'42501',null,'client rejected');
reset role;
select set_config('request.jwt.claim.role','service_role',true);
select set_config('request.jwt.claims','{"role":"service_role"}',true); set local role service_role;
select throws_ok($$select public.backend_expire_due_booking_matches(0)$$,'22023','Batch limit must be between 1 and 100.','lower bound enforced');
select throws_ok($$select public.backend_expire_due_booking_matches(101)$$,'22023','Batch limit must be between 1 and 100.','upper bound enforced');
reset role;
update public.booking_requests set status='searching', searching_at=clock_timestamp() where id='a7032000-0000-0000-0000-000000000001';
select set_config('request.jwt.claim.role','service_role',true); set local role service_role;
select public.backend_create_driver_match_offer('a7032000-0000-0000-0000-000000000001','a7020000-0000-0000-0000-000000000001','a7021000-0000-0000-0000-000000000001',3000,(select version from public.booking_requests where id='a7032000-0000-0000-0000-000000000001'));
reset role;
with observed as (select clock_timestamp() as now)
update public.driver_match_offers set offered_at=observed.now-interval '15 seconds',expires_at=observed.now from observed;
select is((select expires_at-offered_at from public.driver_match_offers),interval '15 seconds','fixture preserves exact 15-second offer lifetime');
select set_config('request.jwt.claims','{"role":"service_role"}',true); set local role service_role;
select is(public.backend_expire_due_booking_matches(25),1,'15 second expired offer processed before search deadline');
select is((select status::text from public.driver_match_offers),'expired','offer reaches terminal expired state');
select is(public.backend_expire_due_booking_matches(25),0,'repeat tick is idempotent');
reset role;
update public.booking_requests set searching_at=clock_timestamp()-interval '91 seconds' where id='a7032000-0000-0000-0000-000000000001';
select set_config('request.jwt.claims','{"role":"service_role"}',true); set local role service_role;
select is(public.backend_expire_due_booking_matches(25),1,'90-second searching window expires');
select is(public.backend_expire_due_booking_matches(25),0,'search expiry repeat is idempotent');
reset role;
select is((select count(*) from public.trips),0::bigint,'expiry creates no Trip');
select is((select count(*) from public.payments),0::bigint,'expiry does not touch payments');
select is((select count(*) from public.audit_records where action='matching.offer_expired'),1::bigint,'expiry audit written once');
select ok(has_function_privilege('service_role','public.backend_expire_due_booking_matches(integer)','execute'),'service role may execute RPC');
select ok(not has_function_privilege('authenticated','public.backend_expire_due_booking_matches(integer)','execute'),'authenticated cannot execute RPC');
select ok(not has_function_privilege('anon','public.backend_expire_due_booking_matches(integer)','execute'),'anon cannot execute RPC');
-- The isolated harness independently checks the exact ordered migration-file/history chain.
-- This fixture asserts the P7 baseline and required scheduler migration without
-- hard-coding the total, which increases when later phases add migrations.
select ok(
  (select count(*) >= 36 from supabase_migrations.schema_migrations)
  and exists (
    select 1 from supabase_migrations.schema_migrations
    where version = '20261111103410'
  ),
  'P7 baseline and scheduler migration present in the full migration chain'
);
select * from finish(); rollback;
