-- Behaviour test for courts, rentals and the clash rule. Fresh database: supabase/tests/fresh.sh courts_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000a','a@x.ch',now()),
 ('00000000-0000-0000-0000-00000000000b','b@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d1','desk@x.ch',now());
select public.create_coach('a@x.ch','Anna') as ca \gset
select public.create_coach('b@x.ch','Bruno') as cb \gset
select public.add_venue_admin('desk@x.ch');
select 'five courts seeded' t, count(*) from courts;                                                          -- 5
select id as c1 from courts where name = 'Court 1' \gset
select id as c2 from courts where name = 'Court 2' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into players (coach_id,name,email) values (:'ca','Lena','lena@x.ch');
insert into work_days (coach_id,day) values (:'ca',current_date+3);
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'ca',current_date+3,'18:00',60,'open',:'c1');   -- ok
select '1 anna last court' t, last_court_id = :'c1' as ok from coaches where id = :'ca';                       -- true
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
insert into work_days (coach_id,day) values (:'cb',current_date+3);
-- 2. Bruno can't overlap Anna on Court 1, can on Court 2, and without a court nothing blocks
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'18:00',60,'open',:'c1');   -- ERROR: Anna's session
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'17:30',90,'open',:'c1');   -- ERROR: Anna's session
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'19:00',60,'open',:'c1');   -- ok (back to back)
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'18:00',60,'open',:'c2');   -- ok (other court)
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'18:30',60,'draft',:'c1');  -- ERROR: Anna's session (drafts count too)
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'21:00',60,'draft',:'c1');  -- ok
select '2 bruno slots' t, count(*) from slots where coach_id = :'cb';                                          -- 3
reset role;
-- 3. the desk rents courts
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
insert into rentals (court_id,day,start_time,duration,name,phone) values (:'c1',current_date+3,'18:30',60,'Meier','+41');    -- ERROR: Anna's or Bruno's session
insert into rentals (court_id,day,start_time,duration,name,phone) values (:'c1',current_date+3,'21:00',60,'Meier','+41');    -- ERROR: Bruno's session (a draft blocks rentals)
insert into rentals (court_id,day,start_time,duration,name,phone) values (:'c1',current_date+3,'20:00',60,'Meier','+41');    -- ok
insert into rentals (court_id,day,start_time,duration,name) values (:'c1',current_date+3,'20:30',60,'Keller');               -- ERROR: a rental (Meier)
select '3 rentals' t, count(*) from rentals;                                                                   -- 1
select '3 created_by set' t, created_by is not null as ok from rentals;                                        -- true
update rentals set paid = true where name = 'Meier';                                                           -- ok
reset role;
-- 4. a coach can't book over a rental, but sees it
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'ca',current_date+3,'20:00',60,'open',:'c1');   -- ERROR: a rental (Meier)
select '4 coach sees rentals' t, count(*) from rentals;                                                       -- 0 (names and phones are the desk's)
insert into rentals (court_id,day,start_time,duration,name) values (:'c2',current_date+3,'21:00',60,'X');                     -- ERROR (rls)
reset role;
-- 5. accepting an off-calendar request puts the session on the chosen court, and clashes are refused
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.request_session(:'ca', current_date+3, '20:00', 'private', '{}', '{}');    -- ok (request has no court yet)
select public.request_session(:'ca', current_date+3, '16:00', 'private', '{}', '{}');    -- ok
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.accept_requests(array(select id from booking_requests where start_time = '20:00'), :'c1');   -- ERROR: a rental (Meier)
select public.accept_requests(array(select id from booking_requests where start_time = '20:00'), :'c2');   -- ok
select public.accept_requests(array(select id from booking_requests where start_time = '16:00'));          -- ok, lands on last court (Court 2)
select '5 anna booked courts' t, string_agg(start_time::text || ' ' || c.name, ', ' order by start_time) from slots s join courts c on c.id = s.court_id where s.coach_id = :'ca' and s.status = 'booked';  -- 16:00 Court 2, 20:00 Court 2
reset role;
-- 6. a player sees courts
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '6 lena sees courts' t, count(*) from courts;                                                          -- 5
select '6 lena sees rentals' t, count(*) from rentals;                                                        -- 0
select '6 anon cannot accept' t, has_function_privilege('anon', 'public.accept_requests(uuid[], uuid, uuid)', 'execute') as ok;  -- false
reset role;
-- 7. everyone signed in sees busy times, nobody sees names
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '7 lena busy times' t, count(*) from court_busy_times where day = current_date+3;                     -- 7 (6 sessions + 1 rental)
select '7 kinds' t, string_agg(distinct kind, ',') from court_busy_times;                                      -- rental,session
reset role;
select '7 anon blocked' t, has_table_privilege('anon', 'public.court_busy_times', 'select') as ok;             -- false
