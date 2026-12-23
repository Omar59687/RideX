-- Local database verification for P9 Y06-V3 Saved Places atomic deletion.
-- Run after local migrations with: supabase test db <this file>
-- This test is transactional and rolls its fixtures back.

begin;
select plan(15);

select has_column('public', 'rider_saved_places', 'revision',
  'saved places expose a server revision');
select has_function('public', 'rider_delete_saved_place_if_unmodified',
  array['uuid', 'bigint', 'timestamptz'],
  'atomic conditional delete RPC exists');
select ok(
  not has_function_privilege('anon',
    'public.rider_delete_saved_place_if_unmodified(uuid, bigint, timestamptz)',
    'execute'),
  'anon cannot execute the delete RPC');
select ok(
  has_function_privilege('authenticated',
    'public.rider_delete_saved_place_if_unmodified(uuid, bigint, timestamptz)',
    'execute'),
  'authenticated can execute the delete RPC');
select has_trigger('public', 'rider_saved_places',
  'rider_saved_places_bump_revision', 'revision trigger is installed');
select ok(exists (
  select 1 from pg_constraint
  where conname = 'rider_saved_places_revision_positive'
), 'positive revision constraint is installed');

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, email_change, email_change_token_new, recovery_token
) values
  ('00000000-0000-0000-0000-000000000000',
   'a7000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated',
   'saved-place-owner-a@ridex.test', '', now(),
   '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000',
   'a7000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated',
   'saved-place-owner-b@ridex.test', '', now(),
   '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '');

insert into auth.sessions(id, user_id) values
  ('a7000000-0000-4000-8000-000000000101', 'a7000000-0000-4000-8000-000000000001'),
  ('a7000000-0000-4000-8000-000000000102', 'a7000000-0000-4000-8000-000000000002');

insert into public.rider_saved_places(id, rider_id, label, kind, location)
values
  ('a7000000-0000-4000-8000-000000000201',
   'a7000000-0000-4000-8000-000000000001', 'Old label', 'bookmark',
   '{"latitude":31.95,"longitude":35.91,"address":"Amman"}'),
  ('a7000000-0000-4000-8000-000000000202',
   'a7000000-0000-4000-8000-000000000002', 'Owner B place', 'bookmark',
   '{"latitude":31.96,"longitude":35.92,"address":"Amman"}');

select is((select revision from public.rider_saved_places
  where id = 'a7000000-0000-4000-8000-000000000201'), 1::bigint,
  'new records start at revision one');

update public.rider_saved_places set label = 'Newer server edit'
where id = 'a7000000-0000-4000-8000-000000000201';
select is((select revision from public.rider_saved_places
  where id = 'a7000000-0000-4000-8000-000000000201'), 2::bigint,
  'server trigger increments revision on update');

set local role authenticated;
select set_config('request.jwt.claim.sub',
  'a7000000-0000-4000-8000-000000000001', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"a7000000-0000-4000-8000-000000000101","exp":4102444800}', true);
select is(public.rider_delete_saved_place_if_unmodified(
  'a7000000-0000-4000-8000-000000000201', 1, null), 'conflict',
  'stale revision returns conflict rather than deleting a newer edit');
reset role;

select is((select label from public.rider_saved_places
  where id = 'a7000000-0000-4000-8000-000000000201'), 'Newer server edit',
  'newer server edit survives stale delete request');

set local role authenticated;
select set_config('request.jwt.claim.sub',
  'a7000000-0000-4000-8000-000000000001', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"a7000000-0000-4000-8000-000000000101","exp":4102444800}', true);
select is(public.rider_delete_saved_place_if_unmodified(
  'a7000000-0000-4000-8000-000000000201', 2, null), 'deleted',
  'matching current revision is deleted');
select is(public.rider_delete_saved_place_if_unmodified(
  'a7000000-0000-4000-8000-000000000201', 2, null), 'not_found',
  'repeated delete is idempotent');
select is(public.rider_delete_saved_place_if_unmodified(
  'a7000000-0000-4000-8000-000000000202', 1, null), 'not_found',
  'cross-account delete is indistinguishable from a missing row');
reset role;

select ok(exists (
  select 1 from public.rider_saved_places
  where id = 'a7000000-0000-4000-8000-000000000202'
    and rider_id = 'a7000000-0000-4000-8000-000000000002'
), 'another rider still owns and retains their saved place');

set local role authenticated;
select set_config('request.jwt.claim.sub',
  'a7000000-0000-4000-8000-000000000001', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"a7000000-0000-4000-8000-000000000199","exp":4102444800}', true);
select throws_ok(
  $$select public.rider_delete_saved_place_if_unmodified(
    'a7000000-0000-4000-8000-000000000202', 1, null)$$,
  '42501', 'Unauthorized rider session.',
  'a missing or replaced auth session is rejected');
reset role;

select * from finish();
rollback;
