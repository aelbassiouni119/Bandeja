-- End-to-end flows across the three sides (coach, player, desk). Fresh database: supabase/tests/fresh.sh flows_test.sql
-- People: coaches Hassan and Bea; Hassan's players Lena, Marco, Sofia, Nora; Bea's player Elias; desk admin Dana.
-- Expected results are in the trailing comments. Lines marked ERROR are meant to fail.
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000c','hassan@x.ch',now()),
 ('00000000-0000-0000-0000-00000000000b','bea@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000b2','marco@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000c3','sofia@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d4','nora@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000e5','elias@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d1','desk@x.ch',now());
select public.create_coach('hassan@x.ch','Hassan Hamdy') as ch \gset
select public.create_coach('bea@x.ch','Bea Keller') as cb \gset
select public.add_venue_admin('desk@x.ch');
select id as c1 from courts where name = 'Court 1' \gset
select id as c2 from courts where name = 'Court 2' \gset
select id as c3 from courts where name = 'Court 3' \gset
select id as c4 from courts where name = 'Court 4' \gset
-- days: D = today+3 (D..D+5 all inside the two-week window); NM = a Monday 2..8 days ahead for the weekly limit
select (current_date+3)::text as d, (current_date+4)::text as d1, (current_date+5)::text as d2, (current_date+8)::text as d5 \gset
select (current_date + ((8 - extract(isodow from current_date)::int) % 7) + case when ((8 - extract(isodow from current_date)::int) % 7) < 2 then 7 else 0 end)::text as nm \gset
select '0 setup' t, (select count(*) from coaches) coaches, (select count(*) from venue_admins where user_id is not null) desk_linked;   -- 2 | 1

-- ================================================================ 1. coach side
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into players (coach_id,name,email,level) values
 (:'ch','Lena H','lena@x.ch',3),(:'ch','Marco B','marco@x.ch',3),(:'ch','Sofia K','sofia@x.ch',3),(:'ch','Nora F','nora@x.ch',3);
update coaches set max_day = 0, max_week = 0 where id = :'ch';   -- no limits while the flows run; limits are tested on Bea
select '1 hassan players' t, count(*), bool_and(user_id is not null) linked from players;   -- 4 | t
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
insert into players (coach_id,name,email) values (:'cb','Elias R','elias@x.ch');
select '1 bea players' t, count(*) from players;   -- 1
reset role;
select id as lena  from players where email='lena@x.ch'  \gset
select id as marco from players where email='marco@x.ch' \gset
select id as sofia from players where email='sofia@x.ch' \gset
select id as nora  from players where email='nora@x.ch'  \gset
select id as elias from players where email='elias@x.ch' \gset

-- 1a. drafts with courts, release
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select '1a release nothing' t, public.release_slots(:'ch');   -- 0
select '1a no empty release row' t, count(*) from releases;   -- 0
insert into slots (coach_id,day,start_time,status,court_id) values
 (:'ch',:'d','17:00','draft',:'c1'),(:'ch',:'d','18:30','draft',:'c1'),(:'ch',:'d1','18:00','draft',:'c2');
select '1a released' t, public.release_slots(:'ch');   -- 3
select '1a all open' t, count(*) filter (where status='open') open, count(*) filter (where release_id is not null) with_release from slots;   -- 3 | 3
select '1a last court remembered' t, last_court_id = :'c2' as ok from coaches where id = :'ch';   -- t
select id as s1 from slots where day = :'d'  and start_time='17:00' \gset
select id as s2 from slots where day = :'d'  and start_time='18:30' \gset
select id as s3 from slots where day = :'d1' and start_time='18:00' \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.release_slots(:'ch');   -- ERROR: Not allowed.
reset role;

-- 1b. two players want the same offered slot; the coach accepts one
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.request_session(:'ch', null, null, 'private', '{}', '{}', :'s1', 1) as r_lena_s1 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.request_session(:'ch', null, null, 'private', '{}', '{}', :'s1', 1) as r_marco_s1 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select '1b open on s1' t, count(*) from booking_requests where slot_id = :'s1' and status = 'open';   -- 1 (0012: the overlapping second slot is refused)
select '1b accept lena' t, public.accept_requests(array[:'r_lena_s1']::uuid[]);   -- 1
select '1b s1 booked' t, status, booked_by = :'lena' as by_lena, court_id = :'c1' as on_c1 from slots where id = :'s1';   -- booked | t | t
select '1b marco filled' t, status, decline_reason from booking_requests where id = :'r_marco_s1';   -- declined | filled
select '1b accept marco again' t, public.accept_requests(array[:'r_marco_s1']::uuid[]);   -- 0
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select '1b marco told' t, kind, text like '%went to someone else%' as ok from notifications where player_id = :'marco';   -- filled | t
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '1b lena told' t, kind, text from notifications where player_id = :'lena';   -- confirmed | Confirmed: <D>, 17:00 with Hassan.
reset role;

-- 1c. coach declines by hand
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.request_session(:'ch', null, null, 'private', '{}', '{}', :'s2', 1) as r_sofia_s2 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.decline_request(:'r_sofia_s2');
select '1c declined' t, status, decline_reason from booking_requests where id = :'r_sofia_s2';   -- declined | coach
select '1c s2 still open' t, status from slots where id = :'s2';   -- open
select public.decline_request(:'r_sofia_s2');   -- ERROR: That request is no longer open.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select '1c sofia told' t, kind, text from notifications where player_id = :'sofia';   -- declined | Your coach can't do <D>, 18:30. Pick another time.
reset role;

-- 1d. off day: accept needs off_day_min (4) open requests that day, unless it is a work day
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.request_session(:'ch', :'d5', '10:00', 'private', '{}', '{}') as r_lena_off \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.accept_requests(array[:'r_lena_off']::uuid[]);   -- ERROR: ... needs 4 requests before you can accept ...
select '1d still open' t, status from booking_requests where id = :'r_lena_off';   -- open
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.request_session(:'ch', :'d5', '11:30', 'private', '{}', '{}') as r_marco_off \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.request_session(:'ch', :'d5', '13:00', 'private', '{}', '{}') as r_sofia_off \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d4';
select public.request_session(:'ch', :'d5', '14:30', 'private', '{}', '{}') as r_nora_off \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select '1d day counts' t, n from public.day_request_counts(:'d5', :'d5');   -- 4
select '1d accept at 4' t, public.accept_requests(array[:'r_lena_off']::uuid[]);   -- 1
select '1d now a work day' t, count(*) from work_days where coach_id = :'ch' and day = :'d5';   -- 1
select '1d slot created' t, status, duration, court_id = :'c2' as on_last_court from slots where day = :'d5' and start_time = '10:00';   -- booked | 90 | t
select '1d accept rest on work day' t, public.accept_requests(array[:'r_marco_off', :'r_sofia_off', :'r_nora_off']::uuid[]);   -- 3 (work day now, count no longer matters)
reset role;

-- 1e. group request: invited player + open seat, join, coach assigns, full
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.request_session(:'ch', null, null, 'group', array[:'marco']::uuid[], '{}', :'s3', 3) as r_grp \gset
select '1e seats' t, seats, (select count(*) from request_party where request_id = :'r_grp') invited from booking_requests where id = :'r_grp';   -- 3 | 1
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select '1e marco invited' t, text from notifications where player_id = :'marco' and kind = 'invite';   -- Sofia invited you to play on <D+1>, 18:00.
select public.respond_invite('request', :'r_grp', true);
select '1e marco joined' t, status from request_party where request_id = :'r_grp' and player_id = :'marco';   -- joined
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select '1e sofia told marco is in' t, text from notifications where player_id = :'sofia' and kind = 'invite_answer';   -- Marco is in for <D+1>, 18:00.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.assign_to_request(:'r_grp', :'nora');
select '1e nora assigned' t, status from request_party where request_id = :'r_grp' and player_id = :'nora';   -- joined
select public.assign_to_request(:'r_grp', :'lena');    -- ERROR: That group session is full.
select public.assign_to_request(:'r_grp', :'elias');   -- ERROR: Not your player.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '1e lena sees open group' t, count(*) from booking_requests where id = :'r_grp';   -- 1
select public.join_group_request(:'r_grp');   -- ERROR: That group session is full.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d4';
select '1e nora told' t, text from notifications where player_id = :'nora' and kind = 'invite';   -- Hassan added you to a group session on <D+1>, 18:00.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select '1e accept group' t, public.accept_requests(array[:'r_grp']::uuid[]);   -- 1
select '1e s3 party' t, string_agg(status, ',' order by status) from slot_party where slot_id = :'s3';   -- joined,joined
select '1e group confirmed notifs' t, count(*) from notifications where kind = 'group_confirmed' and ref_id = :'s3';   -- 3
reset role;

-- 1f. limits on Bea's side: max_day 1, max_week 2 (Elias has nothing yet)
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
update coaches set max_day = 1, max_week = 2 where id = :'cb';
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000e5';
select public.request_session(:'cb', :'nm', '09:00', 'private', '{}', '{}') as r_e1 \gset
select public.request_session(:'cb', :'nm', '11:00', 'private', '{}', '{}');                       -- ERROR: up to 1 session(s) a day
select public.request_session(:'cb', (:'nm'::date + 1)::date, '09:00', 'private', '{}', '{}') as r_e2 \gset
select public.request_session(:'cb', (:'nm'::date + 2)::date, '09:00', 'private', '{}', '{}');     -- ERROR: up to 2 session(s) a week
select '1f elias open requests' t, count(*) from booking_requests where player_id = :'elias' and status = 'open';   -- 2
select public.cancel_request(:'r_e2');
select public.request_session(:'cb', (:'nm'::date + 2)::date, '09:00', 'private', '{}', '{}') as r_e3 \gset
select '1f after cancel one more fits' t, count(*) from booking_requests where player_id = :'elias' and status = 'open';   -- 2
reset role;

-- ================================================================ 2. player side
-- 2a. own name and photo
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
update players set own_name = 'Leni' where id = :'lena';          -- ERROR: Players choose their own name and photo.
update players set photo_path = 'x.jpg' where id = :'lena';       -- ERROR: Players choose their own name and photo.
update players set name = 'Lena (Tue)' where id = :'lena';        -- ok
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
update players set own_name = 'Lena Hartmann', photo_path = 'lena.jpg' where id = :'lena';   -- ok
update players set level = 7 where id = :'lena';                  -- ERROR: Only your coach can change that
update players set name = 'Boss' where id = :'lena';              -- ERROR: Only your coach can change that
select '2a lena row' t, name, own_name, level from players where id = :'lena';   -- Lena (Tue) | Lena Hartmann | 3.00
select '2a lena sees players table' t, count(*) from players;   -- 1
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select '2a marco sees lena as' t, name from player_cards where id = :'lena';   -- Lena Hartmann
reset role;

-- 2b. allow_invites off: hidden from players without a shared session, still visible to session partners and the coach
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d4';
update players set allow_invites = false where id = :'nora';
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '2b lena cards' t, string_agg(name, ',' order by name) from player_cards;   -- Lena Hartmann,Marco B,Sofia K
select '2b lena mates' t, count(*) from public.my_mates();   -- 2
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select '2b marco still sees nora (shared session)' t, count(*) from player_cards where id = :'nora';   -- 1
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select '2b coach sees all cards' t, count(*) from player_cards;   -- 4
-- more offered slots for the player flows
insert into slots (coach_id,day,start_time,status,court_id) values (:'ch',:'d2','17:00','open',:'c1'),(:'ch',:'d2','18:30','open',:'c1');
reset role;
select id as s4 from slots where day = :'d2' and start_time='17:00' \gset
select id as s5 from slots where day = :'d2' and start_time='18:30' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.request_session(:'ch', null, null, 'group', array[:'nora']::uuid[], '{}', :'s4', 2);   -- ERROR: You can only invite players who allow invites.

-- 2c. cancel_request
select public.request_session(:'ch', null, null, 'private', '{}', '{}', :'s4', 1) as r_lena_s4 \gset
select public.cancel_request(:'r_lena_s4');
select '2c cancelled' t, status from booking_requests where id = :'r_lena_s4';   -- cancelled
select public.cancel_request(:'r_lena_s4');   -- ERROR: That request is no longer open.
select public.request_session(:'ch', null, null, 'private', '{}', '{}', :'s4', 1) as r_lena_s4b \gset
select '2c can request again after cancel' t, status from booking_requests where id = :'r_lena_s4b';   -- open
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.cancel_request(:'r_lena_s4b');   -- ERROR: Request not found. (not Marco's)
reset role;

-- 2d. leave_request
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.request_session(:'ch', null, null, 'group', array[:'marco']::uuid[], '{}', :'s5', 2) as r_grp2 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.respond_invite('request', :'r_grp2', true);
select public.leave_request(:'r_grp2');
select '2d marco left' t, status from request_party where request_id = :'r_grp2' and player_id = :'marco';   -- declined
select public.leave_request(:'r_grp2');   -- ERROR: You are not in that request.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select '2d sofia told' t, text from notifications where player_id = :'sofia' and text like 'Marco left%';   -- Marco left your session request for <D+2>, 18:30.
select '2d seat free again' t, public.request_seats_taken(:'r_grp2');   -- ERROR: permission denied (internal function)
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.join_group_request(:'r_grp2');   -- ok: Marco's seat is free
select '2d lena joined' t, status from request_party where request_id = :'r_grp2' and player_id = :'lena';   -- joined
reset role;

-- 2e. notifications: only the recipient reads them
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '2e lena reads only hers' t, count(*) = count(*) filter (where player_id = :'lena') as ok, count(*) > 0 as some from notifications;   -- t | t
select '2e lena reads marco' t, count(*) from notifications where player_id = :'marco';   -- 0
update notifications set read_at = now() where player_id = :'lena';   -- ok
update notifications set text = 'hacked' where player_id = :'lena';   -- ERROR: Only read_at can change.
delete from notifications where player_id = :'lena';                   -- ERROR: permission denied
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select '2e coach reads all of his' t, count(*) > 4 as ok, count(*) filter (where coach_id <> :'ch') other_coach from notifications;   -- t | 0
reset role;

-- 2f. a player of coach A sees nothing of coach B
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000e5';
select '2f elias sees slots' t, count(*) from slots;   -- 0 (Bea has none)
select '2f elias cards' t, string_agg(name, ',') from player_cards;   -- Elias R
select '2f elias coaches' t, string_agg(name, ',') from coaches;   -- Bea Keller
select '2f elias work days' t, count(*) from work_days;   -- 0
select public.request_session(:'ch', null, null, 'private', '{}', '{}', :'s4', 1);   -- ERROR: You are not a player of this coach.
select public.join_group_request(:'r_grp2');   -- ERROR: You are not a player of this coach.
select '2f elias open group ids' t, count(*) from public.open_group_request_ids();   -- 0
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '2f lena sees bea requests' t, count(*) from booking_requests where coach_id = :'cb';   -- 0
select '2f lena sees hassan slots' t, count(*) from slots;   -- 5 (open s2,s4,s5 + s1 and the D+5 10:00 session she booked; not s3 or the others' off-day bookings)
reset role;

-- ================================================================ 3. desk side
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into reviews (coach_id,player_id,day,mood,ratings) values (:'ch', :'lena', current_date-1, 'good', '{"Wall play":3}') returning id as rv \gset
insert into review_private values (:'rv', :'ch', '{"Needs more drills"}');
insert into assessments (coach_id,player_id,scores,weights,total,max_total,level) values (:'ch', :'lena', '{"Wall play":3}', '{"Wall play":2}', 6, 10, 3.5);
select '3 hassan is desk' t, public.is_venue_admin();   -- f
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select '3 desk is desk' t, public.is_venue_admin();   -- t
select '3 desk reads' t, (select count(*) from coaches) coaches, (select count(*) from players) players, (select count(*) from slots) slots,
  (select count(*) from booking_requests) requests, (select count(*) from work_days) work_days;   -- 2 | 5 | 9 | 14 | 1
select '3 desk never reads' t, (select count(*) from reviews) reviews, (select count(*) from review_private) private,
  (select count(*) from assessments) assessments, (select count(*) from notifications) notifs, (select count(*) from asks) asks;   -- 0 | 0 | 0 | 0 | 0
select public.accept_requests(array[:'r_lena_s4b']::uuid[]);   -- ERROR: Not allowed.
select public.decline_request(:'r_lena_s4b');                  -- ERROR: Not allowed.
update slots set status = 'draft' where id = :'s4';            -- silently 0 rows (rls)
select '3 desk cannot edit slots' t, status from slots where id = :'s4';   -- open

-- 3a. rentals
insert into rentals (court_id,day,start_time,duration,name,phone) values (:'c3', :'d', '10:00', 60, ' Meier ', '+41 79');   -- ok
select '3a rental saved' t, name, created_by is not null as by_desk from rentals;   -- Meier | t
insert into rentals (court_id,day,start_time,duration,name) values (:'c1', :'d', '17:00', 60, 'Keller');   -- ERROR: That court is taken then by Hassan's session.
insert into rentals (court_id,day,start_time,duration,name) values (:'c1', :'d', '16:30', 60, 'Keller');   -- ERROR: overlaps 17:00 start
insert into rentals (court_id,day,start_time,duration,name) values (:'c1', :'d', '18:30', 60, 'Keller');   -- ERROR: s2 is open (offered) on c1 at 18:30
insert into rentals (court_id,day,start_time,duration,name) values (:'c2', :'d', '17:00', 60, 'Keller');   -- ok (other court)
insert into rentals (court_id,day,start_time,duration,name) values (:'c3', :'d', '10:30', 60, 'Weber');    -- ERROR: a rental (Meier)
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into slots (coach_id,day,start_time,status,court_id) values (:'ch', :'d', '20:00', 'draft', :'c1');   -- a draft plan on c1 20:00-21:30
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
insert into rentals (court_id,day,start_time,duration,name) values (:'c1', :'d', '20:30', 60, 'Keller');   -- ERROR: Hassan's session (a draft blocks rentals)
select '3a rentals' t, count(*) from rentals;   -- 2
select '3a busy times on D' t, count(*) filter (where kind='session') sessions, count(*) filter (where kind='rental') rentals from court_busy_times where day = :'d';   -- 3 | 2
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '3a lena busy times on D' t, count(*) from court_busy_times where day = :'d';   -- 5 (same as the desk; no names)
select '3a lena sees rentals' t, count(*) from rentals;   -- 0
reset role;

-- 3b. moves
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.propose_move(:'s1', :'d', '10:00', :'c3', null);   -- ERROR: That court is taken then by a rental (Meier).
select public.propose_move(:'s1', :'d', '21:30', :'c2', 'Court 1 closes early') as mv1 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select '3b coach sees move' t, status, note from moves where id = :'mv1';   -- open | Court 1 closes early
select public.answer_move(:'mv1', true);
select '3b s1 moved' t, start_time, court_id = :'c2' as on_c2, status from slots where id = :'s1';   -- 21:30:00 | t | booked
select '3b move accepted' t, status, answered_at is not null as answered from moves where id = :'mv1';   -- accepted | t
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '3b lena told' t, text from notifications where player_id = :'lena' and kind = 'moved';   -- Your session with Hassan moved to <D>, 21:30, Court 2.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.propose_move(:'s1', :'d1', '09:00', :'c2', null) as mv2 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.answer_move(:'mv2', false);
select '3b declined' t, status from moves where id = :'mv2';   -- declined
select '3b s1 unchanged' t, day = :'d'::date and start_time = '21:30' as ok from slots where id = :'s1';   -- t
select public.answer_move(:'mv2', true);   -- ERROR: That move was already answered.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.propose_move(:'s1', :'d', '18:30', :'c3', null);   -- ERROR (0012): The coach already has a session then. (s2 is at 18:30)
select public.propose_move(:'s1', :'d', '22:00', :'c3', null) as mv3 \gset
select '3b proposal on a free time' t, status from moves where id = :'mv3';   -- open
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.cancel_move(:'mv3');         -- ERROR: Only the desk can cancel a move.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.cancel_move(:'mv3');
select '3b cancelled' t, status from moves where id = :'mv3';   -- cancelled
select public.propose_move(:'s3', :'d1', '18:00', :'c2', null);   -- ERROR: That is where the session already is.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '3b lena sees moves' t, count(*) from moves;   -- 0
reset role;

-- 3c. the desk adds coaches (add_coach_to_provider) and one role per email
select id as prov from providers limit 1 \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.add_coach_to_provider(:'prov', 'carla@x.ch', 'Carla C') as cc \gset
select '3c desk added carla' t, status, email from provider_coaches pc join coaches c on c.id = pc.coach_id where c.id = :'cc';   -- active | carla@x.ch
select public.add_coach_to_provider(:'prov', 'lena@x.ch', 'Lena');     -- ERROR: That email belongs to a player.
select public.add_coach_to_provider(:'prov', 'desk@x.ch', 'Desk');     -- ERROR: That email belongs to the desk.
select public.add_coach_to_provider(:'prov', 'bea@x.ch', 'Bea');       -- ERROR: That coach is already here.
select public.add_coach_to_provider(:'prov', 'nope', 'Nope N');        -- ERROR: Enter a valid email.
select public.add_coach_to_provider(:'prov', 'dani@x.ch', 'Dani D') as cd \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into players (coach_id,name,email) values (:'ch','Bea again','bea@x.ch');     -- ok: coach Bea is also Hassan's player
select '3c bea has a player row too' t, count(*) from players where email = 'bea@x.ch';   -- 1
delete from players where email = 'bea@x.ch';
insert into players (coach_id,name,email) values (:'ch','Hassan self','hassan@x.ch'); -- ok: a coach may be their own player
delete from players where email = 'hassan@x.ch';
insert into players (coach_id,name,email) values (:'ch','Desk P','desk@x.ch');       -- ERROR: That email belongs to the desk. Use a personal email for a player account.
select '3c desk is not a player' t, count(*) from players where email = 'desk@x.ch';  -- 0
delete from players where email = 'desk@x.ch';
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.add_coach_to_provider(:'prov', 'x@x.ch', 'X Y');   -- ERROR: Only the desk can add coaches.
reset role;

-- ================================================================ 4. overlaps and edge cases
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
-- 4a. same coach, two slots at the same minute (even on another court)
insert into slots (coach_id,day,start_time,status,court_id) values (:'ch', :'d1', '18:00', 'draft', :'c4');   -- ERROR: duplicate key (coach_id, day, start_time)
-- 4b. same coach, overlapping but not identical start times, different courts: allowed by the schema
insert into slots (coach_id,day,start_time,status,court_id) values (:'ch', :'d1', '18:30', 'draft', :'c4');   -- ok (18:00-19:30 and 18:30-20:00 overlap for the coach!)
select '4b coach double-booked' t, count(*) from slots where coach_id = :'ch' and day = :'d1';   -- 1 (0012 refuses the overlap)
delete from slots where coach_id = :'ch' and day = :'d1' and start_time = '18:30';
-- 4c. accept an off-calendar request with p_court on a taken court
insert into work_days (coach_id,day) values (:'ch', :'d');
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.request_session(:'ch', :'d', '10:00', 'private', '{}', '{}') as r_marco_d10 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.accept_requests(array[:'r_marco_d10']::uuid[], :'c3');   -- ERROR: That court is taken then by a rental (Meier).
select '4c request still open' t, status from booking_requests where id = :'r_marco_d10';   -- open
select '4c accept on free court' t, public.accept_requests(array[:'r_marco_d10']::uuid[], :'c4');   -- 1
select '4c on c4' t, court_id = :'c4' as ok from slots where day = :'d' and start_time = '10:00';   -- t
-- 4d. p_court is ignored for a request on an offered slot (the slot keeps its own court)
select '4d accept offered with other court' t, public.accept_requests(array[:'r_lena_s4b']::uuid[], :'c4');   -- 1
select '4d s4 keeps c1' t, court_id = :'c1' as ok, status from slots where id = :'s4';   -- t | booked
-- 4e. releasing when nothing is draft (the D 20:00 draft exists, so first release it)
select '4e release draft' t, public.release_slots(:'ch');   -- 1
select '4e release again' t, public.release_slots(:'ch');   -- 0
select '4e releases rows' t, count(*) from releases where coach_id = :'ch';   -- 2
-- 4f. deleting an offered slot that has open requests: requests vanish, nobody is told
insert into slots (coach_id,day,start_time,status,court_id) values (:'ch', :'d2', '20:00', 'open', :'c1') returning id as s6 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.request_session(:'ch', null, null, 'private', '{}', '{}', :'s6', 1) as r_marco_s6 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
delete from slots where id = :'s6';
select '4f request kept, declined' t, status, decline_reason from booking_requests where id = :'r_marco_s6';   -- declined | coach (0012)
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select '4f marco told' t, count(*) from notifications where player_id = :'marco' and ref_id = :'r_marco_s6';   -- 1 (0012: no longer offered)
reset role;
-- 4g. a player in two coaches
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
insert into players (coach_id,name,email) values (:'cb','Lena again','lena@x.ch');   -- ERROR: That player already has a coach.
select '4g bea players' t, count(*) from players;   -- 1
reset role;
-- 4h. a slot saved without a court gets a free one (0012), so a rental on that court is refused
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into slots (coach_id,day,start_time,status) values (:'ch', :'d2', '21:00', 'open');   -- court filled in
select '4h slot got a court' t, court_id is not null as ok from slots where coach_id = :'ch' and day = :'d2' and start_time = '21:00';   -- t
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
insert into rentals (court_id,day,start_time,duration,name) select court_id, :'d2', '21:00', 60, 'Keller' from slots where coach_id = :'ch' and day = :'d2' and start_time = '21:00';   -- ERROR: taken by Hassan's session
select '4h rentals total' t, count(*) from rentals;   -- 2
-- 4i. a cancelled/declined request no longer blocks a new one on the same slot; s2 is still open
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.request_session(:'ch', null, null, 'private', '{}', '{}', :'s2', 1) as r_sofia_s2b \gset
select '4i sofia re-requests s2' t, status from booking_requests where id = :'r_sofia_s2b';   -- open
reset role;
-- 4k. an off-calendar request that overlaps (but does not equal) an existing session: accepted, the coach is double-booked
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into work_days (coach_id,day) values (:'ch', :'d1');
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.request_session(:'ch', :'d1', '18:45', 'private', '{}', '{}');   -- ERROR (0012): There is already a session at that time.
select '4k no overlapping request' t, count(*) from booking_requests where coach_id = :'ch' and day = :'d1' and start_time = '18:45';   -- 0
select '4k hassan sessions D+1' t, string_agg(start_time::text || '-' || (start_time + make_interval(mins => duration))::text, ' ' order by start_time) from slots where coach_id = :'ch' and day = :'d1' and status = 'booked';   -- 18:00:00-19:30:00 only
reset role;
-- 4j. nothing granted to anon
select '4j anon' t, has_table_privilege('anon', 'public.rentals', 'select') rentals, has_table_privilege('anon', 'public.moves', 'select') moves,
  has_function_privilege('anon', 'public.propose_move(uuid, date, time, uuid, text)', 'execute') propose,
  has_function_privilege('anon', 'public.add_coach_to_provider(uuid, text, text)', 'execute') invite;   -- f | f | f | f
select '4j internal fns hidden' t, has_function_privilege('authenticated', 'public.request_seats_taken(uuid)', 'execute') seats,
  has_function_privilege('authenticated', 'public.court_busy(uuid, date, time, int, uuid, uuid)', 'execute') busy,
  has_function_privilege('authenticated', 'public.add_venue_admin(text, text, text)', 'execute') add_admin;   -- f | f | f
