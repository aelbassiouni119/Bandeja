-- Behaviour test for row security and booking functions. Run after stubs + migration.
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000c','coach@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000b2','marco@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000c3','sofia@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d4','stranger@x.ch',now());
select public.create_coach('Coach@x.ch','Hassan') as coach_id \gset
select (select user_id is not null from coaches) as coach_linked, (select count(*) from test_skills) skills, (select count(*) from review_options) opts;

-- coach acts
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into players (coach_id,name,email,level) values (:'coach_id','Lena H','LENA@x.ch',3.2),(:'coach_id','Marco B','marco@x.ch',2.4),(:'coach_id','Sofia K','sofia@x.ch',4.1),(:'coach_id','Nora F','nora@x.ch',1.5);
select name, user_id is not null as linked from players order by name;
insert into groups (coach_id,name) values (:'coach_id','Tue') returning id as g \gset
insert into group_members select :'g', id, :'coach_id' from players where email in ('lena@x.ch','marco@x.ch');
insert into slots (coach_id,day,start_time,status) values (:'coach_id', current_date+3,'17:30','draft'),(:'coach_id', current_date+3,'19:00','draft'),(:'coach_id', current_date+4,'19:00','draft');
select public.release_slots(:'coach_id') as released;
insert into reviews (coach_id,player_id,day,mood,ratings) select :'coach_id', id, current_date-1,'good','{"Wall play":3}' from players where email='lena@x.ch' returning id as rv \gset
insert into review_private values (:'rv', :'coach_id', '{"Needs more drills"}');
reset role;

-- Lena (player)
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select 'lena sees players' t, count(*) from players;                 -- 1 (herself)
select 'lena sees cards' t, string_agg(name, ',' order by name) from player_cards;   -- everyone who allows invites (0003)
select 'lena sees review' t, count(*) from reviews;                  -- 1
select 'lena sees private' t, count(*) from review_private;          -- 0
select 'lena open slots' t, count(*) from slots;                     -- 3
update players set level = 7 where email='lena@x.ch';                -- error
update players set phone = '+41' where email='lena@x.ch';            -- ok
select id as marco from player_cards where name='Marco B' \gset
select id as sofia from player_cards where name='Sofia K' \gset
select id as s1 from slots where start_time='17:30' \gset
select id as s2 from slots where start_time='19:00' and day=current_date+3 \gset
select id as s3 from slots where day=current_date+4 \gset
-- booking is request-then-accept now (0003): Lena requests three offered slots, the coach confirms them
select public.request_session(:'coach_id', null, null, 'group', array[:'marco']::uuid[], '{Tom}', :'s1', 3) as rq1 \gset
select public.request_session(:'coach_id', null, null, 'private', '{}', '{}', :'s1', 1);   -- error: already requested
select public.request_session(:'coach_id', null, null, 'private', '{}', '{}', :'s2', 1) as rq2 \gset
select public.request_session(:'coach_id', null, null, 'private', '{}', '{}', :'s3', 1) as rq3 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select 'coach accepted' t, public.accept_requests(array[:'rq1', :'rq2', :'rq3']::uuid[]);   -- 3
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select 'lena week count' t, public.count_sessions((select id from players where user_id=auth.uid()), current_date, current_date+14);
select public.request_session(:'coach_id', current_date+5,'18:00');                -- error: week full (3) if same week; else ok
reset role;

-- Marco (invited)
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select 'marco sees slots' t, count(*) from slots;            -- open (0 left?) + s1 invited
select 'marco party rows' t, count(*) from slot_party;       -- 1
select 'marco cards' t, string_agg(name, ',' order by name) from player_cards;  -- everyone who allows invites (0003)
select public.respond_invite('slot', :'s1', true);
select 'marco sees lena private review?' t, count(*) from reviews;  -- 0
select public.release_slots((select id from coaches));          -- error not allowed
reset role;

-- Stranger
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d4';
select 'stranger players' t, count(*) from players;
select 'stranger slots' t, count(*) from slots;
select 'stranger coaches' t, count(*) from coaches;
select 'stranger cards' t, count(*) from player_cards;
reset role;

-- Off-day requests, then coach accepts
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.request_session(:'coach_id', current_date+6,'18:00') as r1 \gset
select * from day_request_counts(current_date, current_date+14);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.accept_requests(array[:'r1']::uuid[]) as accepted;
select day=current_date+6 as work_day_added from work_days;
select status from booking_requests;
reset role;

-- ---------------- security regressions (from the review) ----------------
-- off-day: accepting below the minimum is refused unless the day is a work day
select 'work day now set, so accept above passed' t;
-- 1. a stranger can't make themselves a coach
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d4';
insert into coaches (email,name,user_id) values ('evil@x.ch','Evil','00000000-0000-0000-0000-0000000000d4');  -- error
reset role;
-- 2. a second coach can't touch the first coach's players
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-0000000000e5','coach2@x.ch',now());
select public.create_coach('coach2@x.ch','Other') as coach2 \gset
select id as lena_id from players where email='lena@x.ch' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000e5';
insert into reviews (coach_id, player_id, day, mood) values (:'coach2', :'lena_id', current_date, 'good');  -- error (FK)
insert into booking_requests (coach_id, player_id, day, start_time) values (:'coach2', :'lena_id', current_date+3, '10:00');  -- error (FK)
reset role;
-- 3. a coach can't attach an account to a player row
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
update players set user_id = '00000000-0000-0000-0000-0000000000d4' where email = 'nora@x.ch';  -- error
reset role;
-- 4. a player added before they sign up gets linked on email confirmation (Supabase Auth runs this without a user JWT)
reset request.jwt.claim.sub;
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-0000000000f6','NORA@x.ch',null);
update auth.users set email_confirmed_at = now() where id = '00000000-0000-0000-0000-0000000000f6';
select 'nora linked' t, user_id = '00000000-0000-0000-0000-0000000000f6' as ok from players where email='nora@x.ch';
-- 5. players can't call internal helpers
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.count_sessions(:'lena_id', current_date, current_date+7);  -- error (permission)
select public.create_coach('x@x.ch','x');                                  -- error (permission)
-- player can't change their own level via a sneaky field
update players set since = '2000-01-01' where user_id = auth.uid();       -- error
reset role;
