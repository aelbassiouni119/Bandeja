-- coach_ticks (0014): bumps on calendar changes; the coach's players read it, strangers do not.
-- Fresh database: supabase/tests/fresh.sh ticks_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000a','a@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000ee','stranger@x.ch',now());
select public.create_coach('a@x.ch','Anna') as ca \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into players (coach_id,name,email) values (:'ca','Lena','lena@x.ch');
insert into work_days (coach_id,day) values (:'ca',current_date+3);
reset role;
update players set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'lena@x.ch';
select n as before from coach_ticks where coach_id = :'ca' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into slots (coach_id,day,start_time,duration,status) values (:'ca',current_date+3,'18:00',60,'draft');
reset role;
select n = :before + 1 as "tick bumped on slot insert" from coach_ticks where coach_id = :'ca';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select count(*) = 1 as "player reads tick" from coach_ticks where coach_id = :'ca';
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000ee';
select count(*) = 0 as "stranger reads nothing" from coach_ticks;
reset role;
