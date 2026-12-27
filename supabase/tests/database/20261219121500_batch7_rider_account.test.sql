begin;

create extension if not exists pgtap with schema extensions;
select no_plan();
-- Exercise RLS on synthetic object records without using the network API.
set local storage.allow_delete_query = 'true';

insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at, confirmation_token, email_change, email_change_token_new, recovery_token)
values
  ('00000000-0000-0000-0000-000000000000', 'c1000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'support-rider@example.com', '', now(), '{"provider":"email","providers":["email"]}', '{"display_name":"Support Rider"}', now(), now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', 'c1000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'support-other-rider@example.com', '', now(), '{"provider":"email","providers":["email"]}', '{"display_name":"Other Rider"}', now(), now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', 'c1000000-0000-0000-0000-000000000011', 'authenticated', 'authenticated', 'support-driver@example.com', '', now(), '{"provider":"email","providers":["email"]}', '{"display_name":"Support Driver"}', now(), now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', 'c1000000-0000-0000-0000-000000000012', 'authenticated', 'authenticated', 'support-other-driver@example.com', '', now(), '{"provider":"email","providers":["email"]}', '{"display_name":"Other Driver"}', now(), now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', 'c1000000-0000-0000-0000-000000000020', 'authenticated', 'authenticated', 'support-admin@example.com', '', now(), '{"provider":"email","providers":["email"]}', '{"display_name":"Support Admin"}', now(), now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', 'c1000000-0000-0000-0000-000000000021', 'authenticated', 'authenticated', 'support-other-admin@example.com', '', now(), '{"provider":"email","providers":["email"]}', '{"display_name":"Other Admin"}', now(), now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', 'c1000000-0000-0000-0000-000000000030', 'authenticated', 'authenticated', 'support-blocked@example.com', '', now(), '{"provider":"email","providers":["email"]}', '{"display_name":"Blocked Rider"}', now(), now(), '', '', '', '');
insert into auth.sessions(id,user_id) values
 ('c1000000-0000-0000-0000-000000000101','c1000000-0000-0000-0000-000000000001'),
 ('c1000000-0000-0000-0000-000000000102','c1000000-0000-0000-0000-000000000002'),
 ('c1000000-0000-0000-0000-000000000111','c1000000-0000-0000-0000-000000000011'),
 ('c1000000-0000-0000-0000-000000000112','c1000000-0000-0000-0000-000000000012'),
 ('c1000000-0000-0000-0000-000000000120','c1000000-0000-0000-0000-000000000020'),
 ('c1000000-0000-0000-0000-000000000121','c1000000-0000-0000-0000-000000000021'),
 ('c1000000-0000-0000-0000-000000000130','c1000000-0000-0000-0000-000000000030');
update public.users set role = 'driver' where id in ('c1000000-0000-0000-0000-000000000011', 'c1000000-0000-0000-0000-000000000012');
update public.users set role = 'admin' where id in ('c1000000-0000-0000-0000-000000000020', 'c1000000-0000-0000-0000-000000000021');
update public.users set is_blocked = true where id = 'c1000000-0000-0000-0000-000000000030';
delete from public.rider_profiles where user_id in ('c1000000-0000-0000-0000-000000000011', 'c1000000-0000-0000-0000-000000000012', 'c1000000-0000-0000-0000-000000000020', 'c1000000-0000-0000-0000-000000000021');
insert into public.driver_profiles (user_id, approval_status, is_online, is_available) values
  ('c1000000-0000-0000-0000-000000000011', 'approved', false, false),
  ('c1000000-0000-0000-0000-000000000012', 'approved', false, false);
insert into public.vehicles (id, driver_id, vehicle_type_code, make, model, color, registration_plate, seat_capacity, is_active) values
  ('c1100000-0000-0000-0000-000000000011', 'c1000000-0000-0000-0000-000000000011', 'economy', 'Toyota', 'Camry', 'White', 'SF 011', 4, true),
  ('c1100000-0000-0000-0000-000000000012', 'c1000000-0000-0000-0000-000000000012', 'economy', 'Toyota', 'Corolla', 'Black', 'SF 012', 4, true);
delete from public.pricing_configurations where vehicle_type_code = 'economy';
insert into public.pricing_configurations (id, vehicle_type_code, pricing_version, base_fare_fils, per_kilometer_fils, per_minute_fils, per_stop_fils, minimum_fare_fils, is_active)
values ('c1200000-0000-0000-0000-000000000001', 'economy', 1, 500, 300, 50, 200, 1000, true);
insert into public.booking_requests (id, rider_id, pickup, destination, vehicle_type_code, payment_method) values
  ('c1200000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', '{"latitude":31.95,"longitude":35.93}', '{"latitude":31.96,"longitude":35.94}', 'economy', 'cash'),
  ('c1200000-0000-0000-0000-000000000012', 'c1000000-0000-0000-0000-000000000002', '{"latitude":31.95,"longitude":35.93}', '{"latitude":31.96,"longitude":35.94}', 'economy', 'cash');
insert into public.fare_quotes (id, booking_request_id, rider_id, status, pickup, destination, route_distance_meters, route_duration_seconds, vehicle_type_code, breakdown, fixed_fare_fils, pricing_configuration_id, pricing_version, quote_version, locked_at) values
  ('c1200000-0000-0000-0000-000000000003', 'c1200000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', 'locked', '{"latitude":31.95,"longitude":35.93}', '{"latitude":31.96,"longitude":35.94}', 1000, 300, 'economy', '{}', 1000, 'c1200000-0000-0000-0000-000000000001', 1, 1, now()),
  ('c1200000-0000-0000-0000-000000000013', 'c1200000-0000-0000-0000-000000000012', 'c1000000-0000-0000-0000-000000000002', 'locked', '{"latitude":31.95,"longitude":35.93}', '{"latitude":31.96,"longitude":35.94}', 1000, 300, 'economy', '{}', 1000, 'c1200000-0000-0000-0000-000000000001', 1, 1, now());
update public.booking_requests set fare_quote_id = case id when 'c1200000-0000-0000-0000-000000000002' then 'c1200000-0000-0000-0000-000000000003'::uuid else 'c1200000-0000-0000-0000-000000000013'::uuid end;
insert into public.trips (id, booking_request_id, fare_quote_id, rider_id, driver_id, vehicle_id, status, payment_method, pickup, destination, route_distance_meters, route_duration_seconds, original_fare_fils, current_fare_fils, completed_at) values
  ('c1200000-0000-0000-0000-000000000004', 'c1200000-0000-0000-0000-000000000002', 'c1200000-0000-0000-0000-000000000003', 'c1000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000011', 'c1100000-0000-0000-0000-000000000011', 'completed', 'cash', '{"latitude":31.95,"longitude":35.93}', '{"latitude":31.96,"longitude":35.94}', 1000, 300, 1000, 1000, now()),
  ('c1200000-0000-0000-0000-000000000014', 'c1200000-0000-0000-0000-000000000012', 'c1200000-0000-0000-0000-000000000013', 'c1000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000012', 'c1100000-0000-0000-0000-000000000012', 'accepted', 'cash', '{"latitude":31.95,"longitude":35.93}', '{"latitude":31.96,"longitude":35.94}', 1000, 300, 1000, 1000, null);
insert into public.payments (id, booking_request_id, trip_id, rider_id, method, fare_quote_id, authorized_amount_fils, final_amount_fils, cash_status) values
  ('c1200000-0000-0000-0000-000000000005', 'c1200000-0000-0000-0000-000000000002', 'c1200000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-000000000001', 'cash', 'c1200000-0000-0000-0000-000000000003', 1000, 1000, 'cashSelected');



-- Seed more completed trips than the canonical history page size.
do $$
declare booking uuid; quote uuid;
begin
  for i in 1..24 loop
    insert into public.booking_requests (rider_id, pickup, destination, vehicle_type_code, payment_method)
    select rider_id, pickup, destination, vehicle_type_code, payment_method
    from public.booking_requests where id = 'c1200000-0000-0000-0000-000000000002'
    returning id into booking;

    insert into public.fare_quotes (booking_request_id, rider_id, status, pickup, destination,
      route_distance_meters, route_duration_seconds, vehicle_type_code, breakdown,
      fixed_fare_fils, pricing_configuration_id, pricing_version, quote_version, locked_at)
    select booking, rider_id, status, pickup, destination, route_distance_meters,
      route_duration_seconds, vehicle_type_code, breakdown, fixed_fare_fils,
      pricing_configuration_id, pricing_version, quote_version, locked_at
    from public.fare_quotes where id = 'c1200000-0000-0000-0000-000000000003'
    returning id into quote;

    update public.booking_requests set fare_quote_id = quote where id = booking;

    insert into public.trips (booking_request_id, fare_quote_id, rider_id, driver_id,
      vehicle_id, status, payment_method, pickup, destination, route_distance_meters,
      route_duration_seconds, original_fare_fils, current_fare_fils, completed_at)
    select booking, quote, rider_id, driver_id, vehicle_id, status, payment_method,
      pickup, destination, route_distance_meters, route_duration_seconds,
      original_fare_fils, current_fare_fils, completed_at
    from public.trips where id = 'c1200000-0000-0000-0000-000000000004';
  end loop;
end;
$$;

select is((select public from storage.buckets where id = 'rider-avatars'), false, 'Avatar bucket is private');
select is((select file_size_limit from storage.buckets where id = 'rider-avatars'), 1048576::bigint, 'Avatar bucket limits uploaded size');

set local role authenticated;
select set_config('request.jwt.claim.sub', 'c1000000-0000-0000-0000-000000000001', true);
select set_config('request.jwt.claims', '{"sub":"c1000000-0000-0000-0000-000000000001","role":"authenticated","session_id":"c1000000-0000-0000-0000-000000000101","exp":4102444800}', true);

select is(public.rider_completed_ride_count(), 25::bigint, 'Rider counts all completed rides beyond a history page');
select is((public.user_create_help_request('trip','Trip question','Please review my trip.',
  'normal','c1200000-0000-0000-0000-000000000004',null,'batch7-owned-trip')).trip_id,
  'c1200000-0000-0000-0000-000000000004'::uuid, 'Support stores the authorized trip ID');
select is((select count(*) from public.user_list_help_requests()), 1::bigint,
  'Owner can reload persisted support history');
select throws_ok($$select public.user_create_help_request('trip','Other trip','Please review this trip.',
  'normal','c1200000-0000-0000-0000-000000000014',null,'batch7-other-trip')$$,
  '42501', null, 'Support rejects another Rider trip ID');
select lives_ok($$insert into storage.objects (bucket_id, name, owner_id, metadata)
  values ('rider-avatars', 'c1000000-0000-0000-0000-000000000001/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.jpg',
  auth.uid()::text, '{"mimetype":"image/jpeg","size":200}')$$, 'Owner can upload a new avatar object');
select throws_ok($$insert into storage.objects (bucket_id, name, owner_id)
  values ('rider-avatars', 'c1000000-0000-0000-0000-000000000002/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.jpg', auth.uid()::text)$$,
  '42501', null, 'Rider cannot upload into another account');
select throws_ok($$insert into storage.objects (bucket_id, name, owner_id)
  values ('rider-avatars', 'c1000000-0000-0000-0000-000000000001/nested/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.jpg', auth.uid()::text)$$,
  '42501', null, 'Non-canonical avatar paths are denied');
select throws_ok($$update public.users set email='other@example.com' where id = auth.uid()$$,
  '42501', null, 'Profile updates cannot change email identity');
select throws_ok($$update public.users set rider_avatar_path=null where id = auth.uid()$$,
  '42501', null, 'Direct writes cannot bypass activation validation');
select is(public.rider_set_avatar_path(null, 'c1000000-0000-0000-0000-000000000001/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.jpg'),
  true, 'Owner can activate an uploaded avatar');
select is(public.rider_set_avatar_path(null, null), false, 'Stale mutation cannot override newer activation');
with removed as (delete from storage.objects where bucket_id = 'rider-avatars' returning id) select is(count(*), 0::bigint, 'Active avatar cannot be deleted') from removed;

select set_config('request.jwt.claim.sub', 'c1000000-0000-0000-0000-000000000002', true);
select set_config('request.jwt.claims', '{"sub":"c1000000-0000-0000-0000-000000000002","role":"authenticated","session_id":"c1000000-0000-0000-0000-000000000102","exp":4102444800}', true);
select is(public.rider_completed_ride_count(), 0::bigint, 'Other Rider cannot count the completed trip and their accepted trip is excluded');
select is((select count(*) from storage.objects where bucket_id = 'rider-avatars'), 0::bigint, 'Other Rider cannot see the object or sign a URL');
select throws_ok($$select public.rider_set_avatar_path(null, 'c1000000-0000-0000-0000-000000000001/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.jpg')$$,
  '22023', null, 'Rider cannot activate another account avatar');
with removed as (delete from storage.objects where bucket_id = 'rider-avatars' returning id) select is(count(*), 0::bigint, 'Other Rider cannot delete the object') from removed;

select set_config('request.jwt.claim.sub', 'c1000000-0000-0000-0000-000000000001', true);
select set_config('request.jwt.claims', '{"sub":"c1000000-0000-0000-0000-000000000001","role":"authenticated","session_id":"c1000000-0000-0000-0000-000000000101","exp":4102444800}', true);
select is(public.rider_set_avatar_path('c1000000-0000-0000-0000-000000000001/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.jpg', null),
  true, 'Owner can clear the active path');
with removed as (delete from storage.objects where bucket_id = 'rider-avatars' returning id) select is(count(*), 1::bigint, 'Owner can clean up a retired object') from removed;

reset role;
delete from auth.sessions where id = 'c1000000-0000-0000-0000-000000000101';
set local role authenticated;
select throws_ok($$select public.rider_completed_ride_count()$$, '42501', null, 'Revoked session cannot count rides');
select throws_ok($$select public.rider_set_avatar_path(null, null)$$, '42501', null, 'Revoked session cannot edit avatar');
reset role;
set local role anon;
select throws_ok($$select public.rider_completed_ride_count()$$, '42501', null, 'Anonymous caller cannot count rides');
select throws_ok($$select public.rider_set_avatar_path(null, null)$$, '42501', null, 'Anonymous caller cannot edit avatar');
reset role;

select * from finish();
rollback;
