-- Behaviour test for shared courts. Run on a fresh database: supabase/tests/fresh.sh courts_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000a','a@x.ch',now()),
 ('00000000-0000-0000-0000-00000000000b','b@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000b1','ben@x.ch',now());
select public.create_coach('a@x.ch','Anna') as ca \gset
select public.create_coach('b@x.ch','Bruno') as cb \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into players (coach_id,name,email) values (:'ca','Lena','lena@x.ch');
insert into work_days (coach_id,day) values (:'ca',current_date+3);
insert into slots (coach_id,day,start_time,duration,status) values (:'ca',current_date+3,'18:00',60,'open');
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
insert into players (coach_id,name,email) values (:'cb','Ben','ben@x.ch');
update coaches set slot_len = 60 where id = :'cb';
insert into work_days (coach_id,day) values (:'cb',current_date+3);
-- 0. no court: Bruno may use the same time (today's behaviour)
insert into slots (coach_id,day,start_time,duration,status) values (:'cb',current_date+3,'18:00',60,'open');       -- ok
select '0 no court, both have 18:00' t, count(*) from slots where day = current_date+3;                              -- 1 (Bruno sees only his)
delete from slots where coach_id = :'cb';
reset role;
-- switch the feature on for both
insert into courts (name) values ('Court 1') returning id as court \gset
update coaches set court_id = :'court' where id in (:'ca', :'cb');
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
-- 1. Bruno cannot offer or book over Anna's 18:00-19:00
insert into slots (coach_id,day,start_time,duration,status) values (:'cb',current_date+3,'18:00',60,'open');      -- ERROR: taken by Anna
insert into slots (coach_id,day,start_time,duration,status) values (:'cb',current_date+3,'17:30',90,'open');      -- ERROR: taken by Anna (overlap)
insert into slots (coach_id,day,start_time,duration,status) values (:'cb',current_date+3,'18:30',60,'booked');    -- ERROR: taken by Anna
insert into slots (coach_id,day,start_time,duration,status) values (:'cb',current_date+3,'19:00',60,'open');      -- ok (back to back)
insert into slots (coach_id,day,start_time,duration,status) values (:'cb',current_date+3,'18:00',60,'draft');     -- ok (draft doesn't count)
update slots set status = 'open' where coach_id = :'cb' and start_time = '18:00';                                 -- ERROR: taken by Anna (release blocked)
select '1 bruno slots' t, string_agg(start_time::text || ' ' || status, ', ' order by start_time) from slots where coach_id = :'cb';  -- 18:00 draft, 19:00 open
reset role;
-- 2. Ben (Bruno's player) cannot request 18:00 off the calendar; Lena (Anna's) can request Anna's offered slot
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b1';
select public.request_session(:'cb', current_date+5, '18:00', 'private', '{}', '{}');    -- ok (another day)
select public.request_session(:'cb', current_date+3, '18:30', 'private', '{}', '{}');    -- ERROR: taken by another coach
select public.request_session(:'cb', current_date+3, '17:00', 'private', '{}', '{}');    -- ok (17:00-18:00, Bruno's slot_len 60)
select '2 ben requests' t, count(*) from booking_requests;                                -- 2
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select id as a_slot from slots where coach_id = :'ca' \gset
select public.request_session(:'ca', null, null, 'private', '{}', '{}', :'a_slot');       -- ok
select '2 lena request on anna slot' t, count(*) from booking_requests where slot_id = :'a_slot';  -- 1
reset role;
-- 3. accepting Ben's 17:00 request creates a slot 17:00-18:00: allowed; Anna then can't add 17:30
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select public.accept_requests(array(select id from booking_requests where coach_id = :'cb' and start_time = '17:00'));  -- ok
select '3 bruno booked 17:00' t, count(*) from slots where coach_id = :'cb' and start_time = '17:00' and status = 'booked';  -- 1
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into slots (coach_id,day,start_time,duration,status) values (:'ca',current_date+3,'17:30',60,'open');      -- ERROR: taken by Bruno
insert into slots (coach_id,day,start_time,duration,status) values (:'ca',current_date+3,'16:00',60,'open');      -- ok
select '3 anna slots' t, count(*) from slots where coach_id = :'ca';                                               -- 2
reset role;
