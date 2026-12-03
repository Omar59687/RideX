begin;

create extension if not exists pgtap with schema extensions;

select plan(26);

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, email_change, email_change_token_new, recovery_token
) values
  ('00000000-0000-0000-0000-000000000000', '90000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'profile-rider@example.com', '', now(), '{"provider":"email","providers":["email"]}', '{"display_name":"Profile Rider"}', now(), now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', '90000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'profile-other@example.com', '', now(), '{"provider":"email","providers":["email"]}', '{"display_name":"Other Rider"}', now(), now(), '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', '90000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'profile-admin@example.com', '', now(), '{"provider":"email","providers":["email"]}', '{"display_name":"Profile Admin"}', now(), now(), '', '', '', '');

update public.users set role = 'admin'
where id = '90000000-0000-0000-0000-000000000003';

-- Auth needs this self-read to build the existing blocked SessionState.
update public.users set is_blocked = true
where id = '90000000-0000-0000-0000-000000000002';

set local role authenticated;
select set_config('request.jwt.claim.sub', '90000000-0000-0000-0000-000000000001', true);
select set_config('request.jwt.claim.role', 'authenticated', true);

select is(
  (select count(*) from public.users where id = auth.uid()),
  1::bigint,
  'authenticated owner can read own user profile row'
);
select is(
  (select count(*) from public.users where id = '90000000-0000-0000-0000-000000000002'),
  0::bigint,
  'authenticated owner cannot read another user profile'
);
select is(
  (select count(*) from public.rider_profiles where user_id = auth.uid()),
  1::bigint,
  'authenticated Rider can read own Rider profile'
);
select is(
  (select count(*) from public.rider_profiles where user_id = '90000000-0000-0000-0000-000000000002'),
  0::bigint,
  'authenticated Rider cannot read another Rider profile'
);

select lives_ok(
  $$update public.users set display_name = 'Updated Rider' where id = auth.uid()$$,
  'owner can update permitted display_name'
);
select is(
  (select display_name from public.users where id = auth.uid()),
  'Updated Rider',
  'permitted display_name update is persisted'
);
select lives_ok(
  $$update public.users set photo_url = 'https://cdn.example.test/avatar.png' where id = auth.uid()$$,
  'owner can update permitted photo_url'
);
select is(
  (select photo_url from public.users where id = auth.uid()),
  'https://cdn.example.test/avatar.png',
  'permitted photo_url update is persisted'
);

select lives_ok(
  $$update public.users set display_name = 'Foreign change' where id = '90000000-0000-0000-0000-000000000002'$$,
  'cross-user update is safely filtered by RLS'
);
reset role;
select is(
  (select display_name from public.users where id = '90000000-0000-0000-0000-000000000002'),
  'Other Rider',
  'cross-user update leaves the other profile unchanged'
);
set local role authenticated;
select set_config('request.jwt.claim.sub', '90000000-0000-0000-0000-000000000001', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select throws_ok(
  $$update public.users set role = 'admin' where id = auth.uid()$$,
  '42501', null,
  'owner cannot change role'
);
select throws_ok(
  $$update public.users set is_blocked = true where id = auth.uid()$$,
  '42501', null,
  'owner cannot change blocked state'
);
select throws_ok(
  $$update public.users set email = 'attacker@example.test' where id = auth.uid()$$,
  '42501', null,
  'owner cannot change email'
);
select throws_ok(
  $$update public.users set id = '90000000-0000-0000-0000-000000000002' where id = auth.uid()$$,
  '42501', null,
  'owner cannot change user id'
);
select throws_ok(
  $$update public.driver_profiles set approval_status = 'approved' where user_id = auth.uid()$$,
  '42501', null,
  'owner cannot change Driver approval decisions'
);

select throws_ok(
  $$update public.users set display_name = '   ' where id = auth.uid()$$,
  '23514', null,
  'blank display name violates schema validation'
);
select throws_ok(
  $$update public.users set display_name = repeat('x', 101) where id = auth.uid()$$,
  '23514', null,
  'display name over 100 characters violates schema validation'
);
select throws_ok(
  $$update public.users set photo_url = 'http://cdn.example.test/avatar.png' where id = auth.uid()$$,
  '23514', null,
  'non-HTTPS photo URL violates schema validation'
);
select throws_ok(
  $$update public.users set photo_url = 'https://example.test/' || repeat('x', 2048) where id = auth.uid()$$,
  '23514', null,
  'photo URL over 2048 characters violates schema validation'
);

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '90000000-0000-0000-0000-000000000002', true);
select set_config('request.jwt.claim.role', 'authenticated', true);

select is(
  (select count(*) from public.users where id = auth.uid()),
  1::bigint,
  'blocked owner can self-read the status needed for blocked-session restoration'
);
select lives_ok(
  $$update public.users set display_name = 'Should not change' where id = auth.uid()$$,
  'blocked owner update is safely filtered by RLS'
);
reset role;
select is(
  (select display_name from public.users where id = '90000000-0000-0000-0000-000000000002'),
  'Other Rider',
  'blocked owner update leaves the profile unchanged'
);

set local role authenticated;
select set_config('request.jwt.claim.sub', '90000000-0000-0000-0000-000000000003', true);
select set_config('request.jwt.claim.role', 'authenticated', true);

select lives_ok(
  $$select public.admin_promote_user_to_driver('90000000-0000-0000-0000-000000000001')$$,
  'non-blocked Admin RPC authorization remains functional'
);

reset role;

select is(
  (select role from public.users where id = '90000000-0000-0000-0000-000000000001'),
  'driver',
  'trusted Admin RPC retains its existing role-change behavior'
);
select is(
  (select approval_status from public.driver_profiles where user_id = '90000000-0000-0000-0000-000000000001'),
  'pending',
  'trusted Admin promotion initializes Driver approval as pending'
);
select ok(
  has_column_privilege('authenticated', 'public.users', 'display_name', 'UPDATE')
  and has_column_privilege('authenticated', 'public.users', 'photo_url', 'UPDATE')
  and not has_column_privilege('authenticated', 'public.users', 'role', 'UPDATE')
  and not has_column_privilege('authenticated', 'public.users', 'is_blocked', 'UPDATE'),
  'existing writable-column allowlist is preserved'
);

select * from finish();
rollback;
