begin;
create extension if not exists pgtap with schema extensions;
select no_plan();
\ir fixtures/p9_y03_completed_trips.sql

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000101","exp":4102444800}',true);
select lives_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000001',5::smallint,'Great trip','["safe_driver","clean_car"]'::jsonb)$$,'Rider submits rating for own completed Trip');
select is((select score from public.ratings where trip_id='d3300000-0000-4000-8000-000000000001'),5::smallint,'rating persists submitted score');
select is((select rater_user_id from public.ratings where trip_id='d3300000-0000-4000-8000-000000000001'),auth.uid(),'Rater identity is derived from authenticated session');
select is((select ratee_user_id from public.ratings where trip_id='d3300000-0000-4000-8000-000000000001'),'d3000000-0000-4000-8000-000000000011'::uuid,'Ratee identity is derived from canonical Trip Driver');
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000001',1::smallint,'changed','[]'::jsonb)$$,'PT409','rating_duplicate','duplicate submission returns stable conflict');
select is((select score from public.ratings where trip_id='d3300000-0000-4000-8000-000000000001'),5::smallint,'duplicate cannot overwrite original score');
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000001',0::smallint,null,'[]'::jsonb)$$,'22023','Rating score is invalid.','scores below one are rejected');
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000001',6::smallint,null,'[]'::jsonb)$$,'22023','Rating score is invalid.','scores above five are rejected');
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000003',5::smallint,repeat('x',1001),'[]'::jsonb)$$,'22023','Rating comment is invalid.','comments over 1000 characters are rejected');
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000003',5::smallint,'','[]'::jsonb)$$,'22023','Rating comment is invalid.','empty non-null comments are rejected');
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000003',5::smallint,null,'"not-an-array"'::jsonb)$$,'22023','Rating feedback tags are invalid.','non-array feedback tags are rejected');
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000003',5::smallint,null,'["Bad Tag"]'::jsonb)$$,'22023','Rating feedback tags are invalid.','malformed feedback tags are rejected');
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000002',5::smallint,null,'[]'::jsonb)$$,'42501','Only the completed Trip Rider can create this Rating.','another Rider completed Trip cannot be rated');
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000004',5::smallint,null,'[]'::jsonb)$$,'42501','Only the completed Trip Rider can create this Rating.','cancelled Trip cannot be rated');
select lives_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000003',4::smallint,'Second trip','[]'::jsonb)$$,'second completed Trip rating succeeds');
select is((select count(*) from public.user_list_ratings('submitted',1)),1::bigint,'submitted history respects page bound');
select is((select count(*) from public.user_list_ratings('submitted',1,
  (select created_at from public.user_list_ratings('submitted',1)),
  (select id from public.user_list_ratings('submitted',1)))),1::bigint,'submitted history cursor returns next row');
select isnt((select id from public.user_list_ratings('submitted',1,
  (select created_at from public.user_list_ratings('submitted',1)),
  (select id from public.user_list_ratings('submitted',1)))),
  (select id from public.user_list_ratings('submitted',1)),'rating cursor does not repeat prior row');
select is((public.user_get_rating((select id from public.ratings where trip_id='d3300000-0000-4000-8000-000000000001'))).trip_id,
  'd3300000-0000-4000-8000-000000000001'::uuid,'Rider reads exact own rating');
select throws_ok($$select * from public.user_list_ratings('received',20)$$,'42501','Rating history is unavailable to this user.','Rider cannot request Driver received history');
select throws_ok($$select * from public.user_list_ratings('submitted',101)$$,'22023','Rating page request is invalid.','history page limit is bounded');
select throws_ok($$select * from public.user_list_ratings('submitted',20,now(),null)$$,'22023','Rating page request is invalid.','partial history cursor is rejected');
select throws_ok($$insert into public.ratings(trip_id,rater_user_id,ratee_user_id,score) values ('d3300000-0000-4000-8000-000000000004',auth.uid(),'d3000000-0000-4000-8000-000000000011',5)$$,'42501',null,'direct Rating insert is denied');
select throws_ok($$update public.ratings set score=1$$,'42501',null,'direct Rating update is denied');
select throws_ok($$delete from public.ratings$$,'42501',null,'direct Rating deletion is denied');
reset role;
select is((select count(*) from public.audit_records where action='rating.created'),2::bigint,'duplicate request emitted no extra audit record');

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000002',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000002","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000102","exp":4102444800}',true);
select is((select count(*) from public.ratings),0::bigint,'other Rider cannot read unrelated Rating rows');
select is((select count(*) from public.user_list_ratings('submitted',20)),0::bigint,'empty Rider history returns no rows');
select throws_ok($$select public.user_get_rating((select id from public.ratings limit 1))$$,'42501','Rating is unavailable to this user.','cross-user exact Rating read is denied');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000011',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000011","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000111","exp":4102444800}',true);
select is((select count(*) from public.ratings),2::bigint,'Driver reads only ratings for their canonical Driver identity');
select is((select count(*) from public.user_list_ratings('received',20)),2::bigint,'Driver received history returns authorized ratings');
select is((public.user_get_rating((select id from public.ratings limit 1))).ratee_user_id,auth.uid(),'Driver reads exact received Rating');
select throws_ok($$select * from public.user_list_ratings('submitted',20)$$,'42501','Rating history is unavailable to this user.','Driver cannot access Rider submitted history');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000012',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000012","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000112","exp":4102444800}',true);
select is((select count(*) from public.ratings),0::bigint,'another Driver cannot read unrelated Driver history');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000020',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000020","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000120","exp":4102444800}',true);
select is((select count(*) from public.ratings),2::bigint,'Admin retains authorized rating moderation visibility');
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000101","exp":1}',true);
select throws_ok($$select public.user_list_ratings('submitted',20)$$,'42501','Active authenticated session required.','expired session history read is denied');
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000001',5::smallint,null,'[]'::jsonb)$$,'42501','Active non-blocked Rider session required.','expired session submission is denied');
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000001","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000199","exp":4102444800}',true);
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000001',5::smallint,null,'[]'::jsonb)$$,'42501','Active non-blocked Rider session required.','revoked session submission is denied');
select set_config('request.jwt.claim.sub','d3000000-0000-4000-8000-000000000030',true);
select set_config('request.jwt.claims','{"sub":"d3000000-0000-4000-8000-000000000030","role":"authenticated","session_id":"d3000000-0000-4000-8000-000000000130","exp":4102444800}',true);
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000001',5::smallint,null,'[]'::jsonb)$$,'42501','Active non-blocked Rider session required.','blocked Rider submission is denied');
reset role;

set local role anon;
select throws_ok($$select public.rider_create_rating('d3300000-0000-4000-8000-000000000001',5::smallint,null,'[]'::jsonb)$$,'42501',null,'anonymous submission is denied');
select throws_ok($$select * from public.user_list_ratings()$$,'42501',null,'anonymous history is denied');
reset role;
select ok(has_table_privilege('authenticated','public.ratings','SELECT'),'authenticated retains RLS-filtered rating reads');
select ok(not has_table_privilege('authenticated','public.ratings','INSERT,UPDATE,DELETE'),'authenticated has no direct rating write access');
select ok(not has_function_privilege('anon','public.rider_create_rating(uuid,smallint,text,jsonb)','EXECUTE'),'anonymous cannot execute submission RPC');
select ok(has_function_privilege('authenticated','public.rider_create_rating(uuid,smallint,text,jsonb)','EXECUTE'),'authenticated can execute guarded submission RPC');

select * from finish();
rollback;
