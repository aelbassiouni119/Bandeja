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
-- 1. Bob is added by the desk (referrals removed in 0016); email with capitals and spaces
reset role;
select public.add_venue_admin('desk1@x.ch');
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-0000000000dd','desk1@x.ch',now()) on conflict do nothing;
select id as prov from providers limit 1 \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000dd';
select public.add_coach_to_provider(:'prov', '  Bob@X.ch ','Bob B') as coach_b \gset
reset role;
select '1 bob email normalised' t, email = 'bob@x.ch' as ok from coaches where id = :'coach_b';   -- true
select '1 bob linked (confirmed user)' t, user_id is not null as ok from coaches where id = :'coach_b';   -- true
select '1 bob has seeded skills' t, count(*) > 0 as ok from test_skills where coach_id = :'coach_b';                           -- true
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
-- 5. A adds a player with Bob's email / updates Lena to Bob's email
insert into players (coach_id,name,email) values (:'coach_a','Bobby','bob@x.ch');   -- ok: a coach may be another coach's player (both views)
select '1 bob is also hassans player' t, user_id is not null as linked from players where email = 'bob@x.ch';   -- t
delete from players where email = 'bob@x.ch';
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
insert into players (coach_id,name,email) values (:'coach_b','Bob self','bob@x.ch');   -- ok: a coach may try the player side with themselves
select '1 bob is his own player too' t, count(*) from players where email = 'bob@x.ch';   -- 1
delete from players where email = 'bob@x.ch';
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select '5 lena unchanged' t, count(*) from players where email = 'lena@x.ch';       -- 1
reset role;
-- 4/6. Bob acts as coach: separate workspace
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select '6 bob my_coach_ids' t, count(*) from public.my_coach_ids();     -- 1
select '6 bob sees A players' t, count(*) from players;                  -- 0
select '6 bob sees A slots' t, count(*) from slots;                      -- 0
insert into players (coach_id,name,email) values (:'coach_b','Lena again','lena@x.ch');   -- ERROR: That player already has a coach.
insert into players (coach_id,name,email) values (:'coach_b','Nora F','nora@x.ch');       -- ok
select '6 bob own player' t, count(*) from players;                      -- 1
reset role;
-- review fixes
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
-- a coach cannot edit their own email or account link
update coaches set email = 'lena@x.ch' where id = :'coach_a';             -- ERROR: Your email cannot be changed here.
update coaches set user_id = '00000000-0000-0000-0000-0000000000a1' where id = :'coach_a';  -- ERROR: Your email cannot be changed here.
select 'coach row intact' t, email = 'coach@x.ch' as ok from coaches where id = :'coach_a';  -- true
update coaches set slot_len = 60 where id = :'coach_a';                   -- ok
select 'coach can still edit settings' t, slot_len = 60 as ok from coaches where id = :'coach_a';  -- true
reset role;
-- signing up later still links coach and player rows
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000dd';
select public.add_coach_to_provider(:'prov', 'dina@x.ch','Dina D') as coach_d \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into players (coach_id,name,email) values (:'coach_a','Omar O','omar@x.ch');
reset role;
reset request.jwt.claim.sub;  -- Supabase Auth writes auth.users without a signed-in user
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-0000000000d4','dina@x.ch',null),('00000000-0000-0000-0000-0000000000a7','omar@x.ch',null);
update auth.users set email_confirmed_at = now() where email in ('dina@x.ch','omar@x.ch');
select 'late signup links coach' t, user_id is not null as ok from coaches where id = :'coach_d';       -- true
select 'late signup links player' t, user_id is not null as ok from players where email = 'omar@x.ch';  -- true
