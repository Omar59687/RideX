begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create table auth.sessions(id uuid primary key, user_id uuid not null, not_after timestamptz);

insert into auth.users (instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,email_change,email_change_token_new,recovery_token)
values
 ('00000000-0000-0000-0000-000000000000','d2000000-0000-0000-0000-000000000001','authenticated','authenticated','p9-y02-rider@example.test','',now(),'{}','{"display_name":"Y02 Rider"}',now(),now(),'','','',''),
 ('00000000-0000-0000-0000-000000000000','d2000000-0000-0000-0000-000000000002','authenticated','authenticated','p9-y02-driver@example.test','',now(),'{}','{"display_name":"Y02 Driver"}',now(),now(),'','','',''),
 ('00000000-0000-0000-0000-000000000000','d2000000-0000-0000-0000-000000000003','authenticated','authenticated','p9-y02-blocked@example.test','',now(),'{}','{"display_name":"Y02 Blocked"}',now(),now(),'','','','');
update public.users set role='driver' where id='d2000000-0000-0000-0000-000000000002';
delete from public.rider_profiles where user_id='d2000000-0000-0000-0000-000000000002';
insert into public.driver_profiles(user_id,approval_status) values ('d2000000-0000-0000-0000-000000000002','approved');
update public.users set is_blocked=true where id='d2000000-0000-0000-0000-000000000003';
insert into auth.sessions values
 ('d2000000-0000-0000-0000-000000000101','d2000000-0000-0000-0000-000000000001',null),
 ('d2000000-0000-0000-0000-000000000102','d2000000-0000-0000-0000-000000000002',null),
 ('d2000000-0000-0000-0000-000000000103','d2000000-0000-0000-0000-000000000003',null);

set local role service_role;
select lives_ok($$select public.backend_create_notification('d2000000-0000-0000-0000-000000000001','test.one','First','Body','{"destination":"notifications"}',null,'y02-one')$$,'trusted backend creates recipient notification');
select lives_ok($$select public.backend_create_notification('d2000000-0000-0000-0000-000000000001','test.two','Second','Body','{"destination":"notifications"}',null,'y02-two')$$,'trusted backend creates another notification');
select lives_ok($$select public.backend_create_notification('d2000000-0000-0000-0000-000000000002','test.driver','Driver','Body','{"destination":"notifications"}',null,'y02-driver')$$,'trusted backend creates Driver notification');
reset role;
insert into public.notifications(recipient_user_id,type_code,title,body,safe_payload,created_at,expires_at)
values ('d2000000-0000-0000-0000-000000000001','test.expired','Expired','Not visible',
  '{"destination":"notifications"}',now()-interval '2 days',now()-interval '1 day');

set local role authenticated;
select set_config('request.jwt.claim.sub','d2000000-0000-0000-0000-000000000001',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d2000000-0000-0000-0000-000000000001","role":"authenticated","session_id":"d2000000-0000-0000-0000-000000000101","exp":4102444800}',true);
select is((select count(*) from public.notifications),2::bigint,'direct table reads are recipient scoped');
select is((select count(*) from public.user_list_notifications(1)),1::bigint,'first bounded page returns one row');
select is((select count(*) from public.user_list_notifications(1,
  (select created_at from public.user_list_notifications(1)),
  (select id from public.user_list_notifications(1)))),1::bigint,'cursor page advances deterministically');
select isnt((select id from public.user_list_notifications(1,
  (select created_at from public.user_list_notifications(1)),
  (select id from public.user_list_notifications(1)))),
  (select id from public.user_list_notifications(1)),'cursor does not repeat a row');
select throws_ok($$select * from public.user_list_notifications(101)$$,'22023','Notification page request is invalid.','page size is bounded');
select throws_ok($$select * from public.user_list_notifications(10,now(),null)$$,'22023','Notification page request is invalid.','partial cursor is rejected');
select is(public.user_unread_notification_count(),2::bigint,'unread count is recipient scoped');
select throws_ok($$select public.user_mark_notification_read((select id from public.notifications where type_code='test.expired'))$$,
  '42501','Notification is unavailable to this user.','expired notification cannot be marked read');
select is((public.user_get_notification((select id from public.notifications where type_code='test.one'))).id,
  (select id from public.notifications where type_code='test.one'),'exact-ID read returns only the owner notification');
select lives_ok($$select public.user_mark_notification_read((select id from public.notifications where type_code='test.one'))$$,'single read persists');
select is(public.user_unread_notification_count(),1::bigint,'single read changes exact unread count');
select throws_ok($$update public.notifications set read_at=now()$$,'42501',null,'direct read-state writes are denied');
select throws_ok($$select public.backend_create_notification(auth.uid(),'bad','No','No')$$,'42501',null,'notification creation remains backend only');
select lives_ok($$select public.user_mark_all_notifications_read()$$,'mark-all persists remaining recipient read state');
select is(public.user_unread_notification_count(),0::bigint,'mark-all updates unread count');
select lives_ok($$select public.user_mark_all_notifications_read()$$,'mark-all is idempotent');
select is((select count(*) from public.notifications where read_at is not null),2::bigint,'read state remains persisted');
select throws_ok($$select public.user_get_notification('d2000000-0000-0000-0000-000000000099')$$,'42501','Notification is unavailable to this user.','unknown and foreign IDs fail closed');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d2000000-0000-0000-0000-000000000002',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d2000000-0000-0000-0000-000000000002","role":"authenticated","session_id":"d2000000-0000-0000-0000-000000000102","exp":4102444800}',true);
select is((select count(*) from public.notifications),1::bigint,'Driver can read only own notification');
select throws_ok($$select public.user_mark_notification_read('d2000000-0000-0000-0000-000000000001')$$,'42501','Notification is unavailable to this user.','cross-user mark-read is denied');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d2000000-0000-0000-0000-000000000001',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d2000000-0000-0000-0000-000000000001","role":"authenticated","session_id":"d2000000-0000-0000-0000-000000000101","exp":1}',true);
select throws_ok($$select public.user_unread_notification_count()$$,'42501','Active authenticated session required.','expired JWT is rejected');
select set_config('request.jwt.claims','{"sub":"d2000000-0000-0000-0000-000000000001","role":"authenticated","session_id":"d2000000-0000-0000-0000-000000000199","exp":4102444800}',true);
select throws_ok($$select public.user_unread_notification_count()$$,'42501','Active authenticated session required.','revoked or unknown session is rejected');
select set_config('request.jwt.claim.sub','d2000000-0000-0000-0000-000000000003',true);
select set_config('request.jwt.claims','{"sub":"d2000000-0000-0000-0000-000000000003","role":"authenticated","session_id":"d2000000-0000-0000-0000-000000000103","exp":4102444800}',true);
select throws_ok($$select public.user_list_notifications()$$,'42501','Active authenticated session required.','blocked account is rejected');
reset role;

select ok(not has_table_privilege('authenticated','public.notifications','INSERT,UPDATE,DELETE'),'ordinary clients have no notification write grants');
select ok(has_function_privilege('authenticated','public.user_list_notifications(integer,timestamp with time zone,uuid)','EXECUTE'),'authenticated can execute guarded list');
select ok(not has_function_privilege('anon','public.user_list_notifications(integer,timestamp with time zone,uuid)','EXECUTE'),'anonymous cannot execute list');
select ok(not has_function_privilege('authenticated','public.backend_create_notification(uuid,text,text,text,jsonb,timestamp with time zone,text)','EXECUTE'),'clients cannot create notifications');

select * from finish();
rollback;
