-- Behaviour test for coach referrals. Run after stubs + 0001..0004 (fresh database): supabase/tests/fresh.sh coaches_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000c','coach@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000b2','bob@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000e5','admin@x.ch',now());
select public.create_coach('coach@x.ch','Hassan') as coach_a \gset
select public.add_coach_admin('coach@x.ch','admin@x.ch');
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into players (coach_id,name,email,level) values (:'coach_a','Lena H','lena@x.ch',3.2);
insert into slots (coach_id,day,start_time,duration,status) values (:'coach_a',current_date+7,'18:00',60,'open');
-- 1. invite Bob (email with capitals and spaces)
select public.invite_coach('  Bob@X.ch ','Bob B') as coach_b \gset
select '1 bob invited by A' t, invited_by = :'coach_a' and email = 'bob@x.ch' as ok from invited_coaches where id = :'coach_b';  -- true
select '1 bob linked (confirmed user)' t, user_id is not null as ok from invited_coaches where id = :'coach_b';                 -- true
reset role;
select '1 bob has seeded skills' t, count(*) > 0 as ok from test_skills where coach_id = :'coach_b';                           -- true
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
-- 2. duplicates
select public.invite_coach('bob@x.ch','Bob again');            -- ERROR: That email is already a coach.
select public.invite_coach('lena@x.ch','Lena');                -- ERROR: That email belongs to a player. One email is either a coach or a player.
-- 5. A adds a player with Bob's email / updates Lena to Bob's email
insert into players (coach_id,name,email) values (:'coach_a','Bobby','bob@x.ch');   -- ERROR: That email belongs to a coach.
update players set email = 'bob@x.ch' where email = 'lena@x.ch';                    -- ERROR: That email belongs to a coach.
select '5 lena unchanged' t, count(*) from players where email = 'lena@x.ch';       -- 1
reset role;
-- admin of A can invite too, referrer is A
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000e5';
select public.invite_coach('carl@x.ch','Carl C') as coach_c \gset
select 'admin invite referrer is A' t, invited_by = :'coach_a' as ok from invited_coaches where id = :'coach_c';             -- true
select 'A lists two invited' t, count(*) from invited_coaches;                                                              -- 2
reset role;
-- 4/6. Bob acts as coach: separate workspace
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select '6 bob my_coach_ids' t, count(*) from public.my_coach_ids();     -- 1
select '6 bob sees A players' t, count(*) from players;                  -- 0
select '6 bob sees A slots' t, count(*) from slots;                      -- 0
select '6 bob invited list' t, count(*) from invited_coaches;            -- 0
insert into players (coach_id,name,email) values (:'coach_b','Lena again','lena@x.ch');   -- ERROR: That player already has a coach.
insert into players (coach_id,name,email) values (:'coach_b','Nora F','nora@x.ch');       -- ok
select '6 bob own player' t, count(*) from players;                      -- 1
reset role;
-- a player cannot invite coaches
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.invite_coach('dan@x.ch','Dan');                            -- ERROR: Only a coach can invite coaches.
select 'lena sees invited' t, count(*) from invited_coaches;             -- 0
reset role;
