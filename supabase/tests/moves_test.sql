-- Behaviour test for session moves proposed by the desk. Fresh database: supabase/tests/fresh.sh moves_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000a','a@x.ch',now()),
 ('00000000-0000-0000-0000-00000000000b','b@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d1','desk@x.ch',now());
select public.create_coach('a@x.ch','Anna') as ca \gset
select public.create_coach('b@x.ch','Bruno') as cb \gset
select public.add_venue_admin('desk@x.ch');
select id as c1 from courts where name = 'Court 1' \gset
select id as c2 from courts where name = 'Court 2' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into players (coach_id,name,email) values (:'ca','Lena','lena@x.ch');
select id as lena from players \gset
insert into work_days (coach_id,day) values (:'ca',current_date+3);
insert into slots (coach_id,day,start_time,duration,status,court_id,booked_by) values (:'ca',current_date+3,'18:00',60,'booked',:'c1',:'lena');
select id as sl from slots \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'19:00',60,'open',:'c2');
reset role;
-- 1. only the desk proposes; the target must be free
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.propose_move(:'sl', current_date+3, '20:00', :'c1', null);           -- ERROR: Only the desk can propose a move.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.propose_move(:'sl', current_date+3, '19:00', :'c2', null);           -- ERROR: taken by Bruno's session
select public.propose_move(:'sl', current_date+3, '18:00', :'c1', null);           -- ERROR: That is where the session already is.
select public.propose_move(:'sl', current_date+3, '20:00', :'c2', 'Court 1 is being cleaned') as mv \gset
select '1 one open move' t, count(*) from moves where status = 'open';            -- 1
select public.propose_move(:'sl', current_date+3, '21:00', :'c2', null);           -- ERROR: There is already an open move for that session.
select '1 slot unchanged' t, start_time = '18:00' and court_id = :'c1' as ok from slots where id = :'sl';   -- true
reset role;
-- 2. only the coach of the slot answers; players can't
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select public.answer_move(:'mv', true);                                            -- ERROR: Not allowed.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.answer_move(:'mv', true);                                            -- ERROR: Not allowed.
select '2 lena sees moves' t, count(*) from moves;                                 -- 0
reset role;
-- 3. coach declines: nothing moves, desk sees declined
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select '3 coach sees the move' t, count(*) from moves where id = :'mv';           -- 1
select public.answer_move(:'mv', false);
select '3 declined' t, status from moves where id = :'mv';                         -- declined
select '3 slot still there' t, start_time = '18:00' as ok from slots where id = :'sl';   -- true
reset role;
-- 4. propose again, coach accepts: slot moves, Lena is told
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.propose_move(:'sl', current_date+4, '18:30', :'c2', null) as mv2 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.answer_move(:'mv2', true);
select '4 accepted' t, status from moves where id = :'mv2';                         -- accepted
select '4 slot moved' t, day = current_date+4 and start_time = '18:30' and court_id = :'c2' as ok from slots where id = :'sl';  -- true
select '4 new work day' t, count(*) from work_days where coach_id = :'ca' and day = current_date+4;   -- 1
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '4 lena told' t, kind, text from notifications where player_id = :'lena';   -- moved | Your session with Anna moved to ..., 18:30, Court 2.
reset role;
-- 4b. an open request on a moved slot moves with it and the requester is told
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'ca',current_date+5,'10:00',60,'open',:'c1');
select id as sl2 from slots where start_time = '10:00' \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.request_session(:'ca', null, null, 'private', '{}', '{}', :'sl2');
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.propose_move(:'sl2', current_date+5, '11:00', :'c1', null) as mv4 \gset
select public.propose_move(:'sl2', current_date-1, '11:00', :'c1', null);           -- ERROR: Pick a time that is still ahead.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into slots (coach_id,day,start_time,duration,status,court_id,booked_by) values (:'ca',current_date+5,'11:30',60,'booked',:'c2',:'lena');  -- overlaps 11:00-12:00 on another court
select public.answer_move(:'mv4', true);                                           -- ERROR: You already have a session then.
delete from slots where start_time = '11:30';
select public.answer_move(:'mv4', true);                                           -- ok
select '4b request moved' t, start_time from booking_requests where slot_id = :'sl2';   -- 11:00:00
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '4b lena told about request' t, count(*) from notifications where text like 'The time you requested moved%';  -- 1
reset role;
-- 5. desk cancels its own open proposal
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.propose_move(:'sl', current_date+4, '20:00', :'c2', null) as mv3 \gset
select public.cancel_move(:'mv3');
select '5 cancelled' t, status from moves where id = :'mv3';                        -- cancelled
reset role;
