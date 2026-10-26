-- Behaviour test for request-based booking. Run after stubs + 0001 + 0002 + 0003 on a fresh database.
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000c','coach@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000b2','marco@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000c3','sofia@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d4','nora@x.ch',now());
select public.create_coach('coach@x.ch','Hassan') as coach_id \gset

set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into players (coach_id,name,email,level) values
 (:'coach_id','Lena H','lena@x.ch',3),(:'coach_id','Marco B','marco@x.ch',3),(:'coach_id','Sofia K','sofia@x.ch',3),(:'coach_id','Nora F','nora@x.ch',3);
update players set allow_invites = false where email = 'nora@x.ch';
insert into slots (coach_id,day,start_time,status) values (:'coach_id', current_date+3,'17:30','draft'),(:'coach_id', current_date+3,'19:00','draft');
select public.release_slots(:'coach_id') as released;                                   -- 2
select id as s1 from slots where start_time='17:30' \gset
select id as s2 from slots where start_time='19:00' \gset
reset role;
select id as lena from players where email='lena@x.ch' \gset
select id as marco from players where email='marco@x.ch' \gset
select id as sofia from players where email='sofia@x.ch' \gset
select id as nora from players where email='nora@x.ch' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select 'lena mates' t, string_agg(name, ',' order by name) from player_cards where id <> :'lena';   -- Marco B,Sofia K
select 'lena sees players table' t, count(*) from players;                                        -- 1

-- book_slot is gone
select public.book_slot(:'s1');                                                                   -- error: does not exist

-- party rules: 2 others ok, 3 others rejected
select public.request_session(:'coach_id', null, null, 'group', array[:'marco',:'sofia']::uuid[], '{Tom}', :'s1', 3);  -- error: up to 2 others
select public.request_session(:'coach_id', null, null, 'group', array[:'marco']::uuid[], '{}', :'s1', 3) as r_lena \gset
select 'lena request seats' t, seats, slot_id = :'s1' as on_slot, day = current_date+3 as day_ok from booking_requests where id = :'r_lena';  -- 3,t,t
select public.request_session(:'coach_id', null, null, 'private', '{}', '{}', :'s1', 1);           -- error: already requested
select 'lena cannot read marco notifs' t, count(*) from notifications where player_id = :'marco';   -- 0 (RLS)
reset role;

-- Marco joins Lena's request by invite; Sofia requests the same slot alone
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select 'marco sees invite' t, count(*) from notifications where kind='invite';                   -- 1
select public.respond_invite('request', :'r_lena', true);
select 'marco in party' t, status from request_party where request_id = :'r_lena' and player_id = :'marco';   -- joined
select public.request_session(:'coach_id', null, null, 'private', '{}', '{}', :'s1', 1);           -- error: already in a request for it
select public.request_session(:'coach_id', current_date+3, '17:30', 'private', '{}', '{}', null, 1);   -- error: already a session at that time
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.request_session(:'coach_id', null, null, 'private', '{}', '{}', :'s1', 1) as r_sofia \gset
select 'sofia sees open group' t, count(*) from booking_requests where id = :'r_lena';            -- 1
select 'sofia sees its party' t, count(*) from request_party where request_id = :'r_lena';         -- 1
select public.join_group_request(:'r_lena');                                                       -- ok (3rd seat)
select 'sofia joined' t, status from request_party where request_id = :'r_lena' and player_id = :'sofia';   -- joined
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d4';
select public.join_group_request(:'r_lena');                                                       -- error: full
reset role;

-- coach confirms Lena's request: slot booked, Sofia's own request declined as filled, notifications
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select 'coach sees requests on s1' t, count(*) from booking_requests where slot_id = :'s1' and status='open';   -- 2
select public.accept_requests(array[:'r_lena']::uuid[]);                                           -- 1
select 'slot booked by lena' t, status = 'booked' and booked_by = :'lena' and request_id = :'r_lena' as ok from slots where id = :'s1';   -- t
select 'slot party copied' t, count(*) from slot_party where slot_id = :'s1' and status='joined';  -- 2
select 'sofia declined filled' t, status, decline_reason from booking_requests where id = :'r_sofia';   -- declined, filled
select 'notifs' t, player_id = :'lena' as lena, kind from notifications where kind in ('group_confirmed','filled') order by kind, lena;
-- expected: 3 x group_confirmed (lena, marco, sofia) and NO filled: sofia's own request lost, but she is in the winning one
select public.accept_requests(array[:'r_sofia']::uuid[]);                                          -- 0 (not open any more)
reset role;

-- cancel: Marco requests s2 with Lena, Lena joins, Marco cancels → Lena notified; cancelling an accepted one fails
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.request_session(:'coach_id', null, null, 'group', array[:'lena']::uuid[], '{}', :'s2', 2) as r_marco \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.respond_invite('request', :'r_marco', true);
select public.cancel_request(:'r_lena');                                                           -- error: not open
select public.leave_request(:'r_marco');
select 'lena left' t, status from request_party where request_id = :'r_marco' and player_id = :'lena';   -- declined
select public.leave_request(:'r_marco');                                                           -- error: not in it
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select 'marco told lena left' t, count(*) from notifications where kind='invite_answer' and text like 'Lena left%';   -- 1
select public.request_session(:'coach_id', null, null, 'group', array[:'sofia']::uuid[], '{}', :'s2', 2);   -- error: already requested s2
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.join_group_request(:'r_marco');                                                      -- ok: Lena's seat is free again (pending invite for sofia? no: she joins)
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.cancel_request(:'r_marco');
select 'marco cancelled' t, status from booking_requests where id = :'r_marco';                    -- cancelled
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select 'lena got cancelled' t, count(*) from notifications where kind='cancelled';                 -- 0 (she had left)
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select 'sofia got cancelled' t, count(*) from notifications where kind='cancelled';                -- 1
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
-- notifications: only read_at may change, no inserts
update notifications set read_at = now() where kind='group_confirmed';                             -- ok
update notifications set text = 'x' where kind='group_confirmed';                                  -- error: only read_at
insert into notifications (coach_id, player_id, kind, text) values (:'coach_id', :'lena', 'filled', 'x');   -- error
reset role;

-- coach: assign Nora to an open group request with free seats, and decline by hand
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.request_session(:'coach_id', null, null, 'group', '{}', '{}', :'s2', 3) as r_sofia2 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.assign_to_request(:'r_sofia2', :'nora');
select 'nora assigned' t, status from request_party where request_id = :'r_sofia2' and player_id = :'nora';   -- joined
select public.decline_request(:'r_sofia2');
select 'declined by coach' t, status, decline_reason from booking_requests where id = :'r_sofia2'; -- declined, coach
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select 'sofia got declined' t, count(*) from notifications where kind='declined';                  -- 1
reset role;
