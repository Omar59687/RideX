-- Run against the isolated local Supabase stack after all migrations.
begin;
select plan(16);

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


create function pg_temp.write_place(
  actor uuid, command uuid, place uuid, revision bigint, label text
) returns jsonb language sql as $$
  select public.rider_write_saved_place(actor, command, place, revision,
    label, 'bookmark', '{"latitude":31.95,"longitude":35.91,"address":"Amman"}');
$$;

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"a7000000-0000-4000-8000-000000000101","exp":4102444800}', true);

select is(pg_temp.write_place('a7000000-0000-4000-8000-000000000001',
 'a7000000-0000-4000-8000-000000000301','a7000000-0000-4000-8000-000000000201',0,'X')->>'status',
 'applied','creates with stable identity');
select is(pg_temp.write_place('a7000000-0000-4000-8000-000000000001',
 'a7000000-0000-4000-8000-000000000301','a7000000-0000-4000-8000-000000000201',0,'X')->'place'->>'revision',
 '1','lost create response replays at revision one');
select throws_ok($$select pg_temp.write_place('a7000000-0000-4000-8000-000000000001',
 'a7000000-0000-4000-8000-000000000301','a7000000-0000-4000-8000-000000000201',0,'Different')$$,
 '22023','Saved place operation was reused.','same operation cannot change payload');
select is(pg_temp.write_place('a7000000-0000-4000-8000-000000000001',
 'a7000000-0000-4000-8000-000000000302','a7000000-0000-4000-8000-000000000202',0,'Y')->>'status',
 'applied','creates second record');

select is(pg_temp.write_place('a7000000-0000-4000-8000-000000000001',
 'a7000000-0000-4000-8000-000000000303','a7000000-0000-4000-8000-000000000201',1,'B updated X')->'place'->>'revision',
 '2','update matches expected revision and increments exactly once');
select is(pg_temp.write_place('a7000000-0000-4000-8000-000000000001',
 'a7000000-0000-4000-8000-000000000304','a7000000-0000-4000-8000-000000000202',1,'A updated Y')->>'status',
 'applied','independent Y update succeeds');
select is(pg_temp.write_place('a7000000-0000-4000-8000-000000000001',
 'a7000000-0000-4000-8000-000000000305','a7000000-0000-4000-8000-000000000201',1,'Stale X')->>'status',
 'conflict','stale same-record write is rejected');
select is(pg_temp.write_place('a7000000-0000-4000-8000-000000000001',
 'a7000000-0000-4000-8000-000000000303','a7000000-0000-4000-8000-000000000201',1,'B updated X')->'place'->>'revision',
 '2','lost update response replays without an additional revision');
select is((select label from public.rider_list_saved_places()
 where id = 'a7000000-0000-4000-8000-000000000201'), 'B updated X','X stayed intact');
select is((select label from public.rider_list_saved_places()
 where id = 'a7000000-0000-4000-8000-000000000202'), 'A updated Y','Y stayed intact');

select set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-4000-8000-000000000002","role":"authenticated","session_id":"a7000000-0000-4000-8000-000000000102","exp":4102444800}', true);
select throws_ok($$select pg_temp.write_place('a7000000-0000-4000-8000-000000000001',
 'a7000000-0000-4000-8000-000000000303','a7000000-0000-4000-8000-000000000201',1,'B updated X')$$,
 '42501','Unauthorized rider session.','replacement account cannot replay an owner operation');
select is(pg_temp.write_place('a7000000-0000-4000-8000-000000000002',
 'a7000000-0000-4000-8000-000000000306','a7000000-0000-4000-8000-000000000201',2,'Cross-account') ->>'status',
 'conflict','authenticated non-owner cannot update the record');
select is((select count(*) from public.rider_list_saved_places()),0::bigint,'other account cannot read records');
select set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"a7000000-0000-4000-8000-000000000102","exp":4102444800}', true);
select throws_ok($$select pg_temp.write_place('a7000000-0000-4000-8000-000000000001',
 'a7000000-0000-4000-8000-000000000307','a7000000-0000-4000-8000-000000000201',2,'Wrong session')$$,
 '42501','Unauthorized rider session.','session must belong to the actor');
select set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"a7000000-0000-4000-8000-000000000101","exp":4102444800}', true);
select is(public.rider_delete_saved_place_if_unmodified(
 'a7000000-0000-4000-8000-000000000201',2,null),'deleted','conditional delete accepts current revision');
select is(pg_temp.write_place('a7000000-0000-4000-8000-000000000001',
 'a7000000-0000-4000-8000-000000000308','a7000000-0000-4000-8000-000000000201',2,'Deleted X')->>'status',
 'conflict','update cannot recreate a deleted row');
reset role;
select * from finish();
rollback;
