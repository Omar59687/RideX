create table auth.sessions(id uuid primary key, user_id uuid not null, not_after timestamptz);

insert into auth.users (instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,
  raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,email_change,email_change_token_new,recovery_token)
values
 ('00000000-0000-0000-0000-000000000000','d3000000-0000-4000-8000-000000000001','authenticated','authenticated','y03-rider@example.test','',now(),'{}','{"display_name":"Y03 Rider"}',now(),now(),'','','',''),
 ('00000000-0000-0000-0000-000000000000','d3000000-0000-4000-8000-000000000002','authenticated','authenticated','y03-other-rider@example.test','',now(),'{}','{"display_name":"Y03 Other Rider"}',now(),now(),'','','',''),
 ('00000000-0000-0000-0000-000000000000','d3000000-0000-4000-8000-000000000011','authenticated','authenticated','y03-driver@example.test','',now(),'{}','{"display_name":"Y03 Driver"}',now(),now(),'','','',''),
 ('00000000-0000-0000-0000-000000000000','d3000000-0000-4000-8000-000000000012','authenticated','authenticated','y03-other-driver@example.test','',now(),'{}','{"display_name":"Y03 Other Driver"}',now(),now(),'','','',''),
 ('00000000-0000-0000-0000-000000000000','d3000000-0000-4000-8000-000000000020','authenticated','authenticated','y03-admin@example.test','',now(),'{}','{"display_name":"Y03 Admin"}',now(),now(),'','','',''),
 ('00000000-0000-0000-0000-000000000000','d3000000-0000-4000-8000-000000000030','authenticated','authenticated','y03-blocked@example.test','',now(),'{}','{"display_name":"Y03 Blocked"}',now(),now(),'','','','');
update public.users set role='driver' where id in ('d3000000-0000-4000-8000-000000000011','d3000000-0000-4000-8000-000000000012');
update public.users set role='admin' where id='d3000000-0000-4000-8000-000000000020';
update public.users set is_blocked=true where id='d3000000-0000-4000-8000-000000000030';
delete from public.rider_profiles where user_id in ('d3000000-0000-4000-8000-000000000011','d3000000-0000-4000-8000-000000000012','d3000000-0000-4000-8000-000000000020');
insert into public.driver_profiles(user_id,approval_status,is_online,is_available) values
 ('d3000000-0000-4000-8000-000000000011','approved',false,false),
 ('d3000000-0000-4000-8000-000000000012','approved',false,false);
insert into auth.sessions(id,user_id) values
 ('d3000000-0000-4000-8000-000000000101','d3000000-0000-4000-8000-000000000001'),
 ('d3000000-0000-4000-8000-000000000102','d3000000-0000-4000-8000-000000000002'),
 ('d3000000-0000-4000-8000-000000000111','d3000000-0000-4000-8000-000000000011'),
 ('d3000000-0000-4000-8000-000000000112','d3000000-0000-4000-8000-000000000012'),
 ('d3000000-0000-4000-8000-000000000120','d3000000-0000-4000-8000-000000000020'),
 ('d3000000-0000-4000-8000-000000000130','d3000000-0000-4000-8000-000000000030');

insert into public.vehicles(id,driver_id,vehicle_type_code,make,model,color,registration_plate,seat_capacity,is_active) values
 ('d3100000-0000-4000-8000-000000000011','d3000000-0000-4000-8000-000000000011','economy','Toyota','Camry','White','Y03-011',4,true),
 ('d3100000-0000-4000-8000-000000000012','d3000000-0000-4000-8000-000000000012','economy','Toyota','Corolla','Black','Y03-012',4,true);
delete from public.pricing_configurations where vehicle_type_code='economy';
insert into public.pricing_configurations(id,vehicle_type_code,pricing_version,base_fare_fils,per_kilometer_fils,per_minute_fils,per_stop_fils,minimum_fare_fils,is_active)
values ('d3200000-0000-4000-8000-000000000001','economy',1,500,300,50,200,1000,true);
insert into public.booking_requests(id,rider_id,pickup,destination,vehicle_type_code,payment_method) values
 ('d3210000-0000-4000-8000-000000000001','d3000000-0000-4000-8000-000000000001','{"latitude":31.95,"longitude":35.93}','{"latitude":31.96,"longitude":35.94}','economy','cash'),
 ('d3210000-0000-4000-8000-000000000002','d3000000-0000-4000-8000-000000000002','{"latitude":31.95,"longitude":35.93}','{"latitude":31.96,"longitude":35.94}','economy','cash'),
 ('d3210000-0000-4000-8000-000000000003','d3000000-0000-4000-8000-000000000001','{"latitude":31.95,"longitude":35.93}','{"latitude":31.96,"longitude":35.94}','economy','cash'),
 ('d3210000-0000-4000-8000-000000000004','d3000000-0000-4000-8000-000000000001','{"latitude":31.95,"longitude":35.93}','{"latitude":31.96,"longitude":35.94}','economy','cash');
insert into public.fare_quotes(id,booking_request_id,rider_id,status,pickup,destination,route_distance_meters,route_duration_seconds,vehicle_type_code,breakdown,fixed_fare_fils,pricing_configuration_id,pricing_version,quote_version,locked_at) values
 ('d3220000-0000-4000-8000-000000000001','d3210000-0000-4000-8000-000000000001','d3000000-0000-4000-8000-000000000001','locked','{"latitude":31.95,"longitude":35.93}','{"latitude":31.96,"longitude":35.94}',1000,300,'economy','{}',1000,'d3200000-0000-4000-8000-000000000001',1,1,now()),
 ('d3220000-0000-4000-8000-000000000002','d3210000-0000-4000-8000-000000000002','d3000000-0000-4000-8000-000000000002','locked','{"latitude":31.95,"longitude":35.93}','{"latitude":31.96,"longitude":35.94}',1000,300,'economy','{}',1000,'d3200000-0000-4000-8000-000000000001',1,1,now()),
 ('d3220000-0000-4000-8000-000000000003','d3210000-0000-4000-8000-000000000003','d3000000-0000-4000-8000-000000000001','locked','{"latitude":31.95,"longitude":35.93}','{"latitude":31.96,"longitude":35.94}',1000,300,'economy','{}',1000,'d3200000-0000-4000-8000-000000000001',1,1,now()),
 ('d3220000-0000-4000-8000-000000000004','d3210000-0000-4000-8000-000000000004','d3000000-0000-4000-8000-000000000001','locked','{"latitude":31.95,"longitude":35.93}','{"latitude":31.96,"longitude":35.94}',1000,300,'economy','{}',1000,'d3200000-0000-4000-8000-000000000001',1,1,now());
update public.booking_requests set fare_quote_id=case id
 when 'd3210000-0000-4000-8000-000000000001' then 'd3220000-0000-4000-8000-000000000001'::uuid
 when 'd3210000-0000-4000-8000-000000000002' then 'd3220000-0000-4000-8000-000000000002'::uuid
 when 'd3210000-0000-4000-8000-000000000003' then 'd3220000-0000-4000-8000-000000000003'::uuid
 else 'd3220000-0000-4000-8000-000000000004'::uuid end;
insert into public.trips(id,booking_request_id,fare_quote_id,rider_id,driver_id,vehicle_id,status,payment_method,pickup,destination,route_distance_meters,route_duration_seconds,original_fare_fils,current_fare_fils,completed_at,terminated_at,termination_reason_code) values
 ('d3300000-0000-4000-8000-000000000001','d3210000-0000-4000-8000-000000000001','d3220000-0000-4000-8000-000000000001','d3000000-0000-4000-8000-000000000001','d3000000-0000-4000-8000-000000000011','d3100000-0000-4000-8000-000000000011','completed','cash','{"latitude":31.95,"longitude":35.93}','{"latitude":31.96,"longitude":35.94}',1000,300,1000,1000,now(),null,null),
 ('d3300000-0000-4000-8000-000000000002','d3210000-0000-4000-8000-000000000002','d3220000-0000-4000-8000-000000000002','d3000000-0000-4000-8000-000000000002','d3000000-0000-4000-8000-000000000012','d3100000-0000-4000-8000-000000000012','completed','cash','{"latitude":31.95,"longitude":35.93}','{"latitude":31.96,"longitude":35.94}',1000,300,1000,1000,now(),null,null),
 ('d3300000-0000-4000-8000-000000000003','d3210000-0000-4000-8000-000000000003','d3220000-0000-4000-8000-000000000003','d3000000-0000-4000-8000-000000000001','d3000000-0000-4000-8000-000000000011','d3100000-0000-4000-8000-000000000011','completed','cash','{"latitude":31.95,"longitude":35.93}','{"latitude":31.96,"longitude":35.94}',1000,300,1000,1000,now(),null,null),
 ('d3300000-0000-4000-8000-000000000004','d3210000-0000-4000-8000-000000000004','d3220000-0000-4000-8000-000000000004','d3000000-0000-4000-8000-000000000001','d3000000-0000-4000-8000-000000000011','d3100000-0000-4000-8000-000000000011','cancelledByRider','cash','{"latitude":31.95,"longitude":35.93}','{"latitude":31.96,"longitude":35.94}',1000,300,1000,1000,null,now(),'rider_cancelled');
