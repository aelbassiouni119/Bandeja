-- 0012: coach overlap, courts always set, delete notifications, desk move onto a busy coach time.
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000c','coach@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000b2','marco@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d1','desk@x.ch',now());
select public.create_coach('coach@x.ch','Hassan') as ch \gset
select public.add_venue_admin('desk@x.ch');
select id as c1 from courts order by name limit 1 \gset
select id as c2 from courts order by name offset 1 limit 1 \gset
select id as c3 from courts order by name offset 2 limit 1 \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into players (coach_id,name,email,level) values (:'ch','Lena H','lena@x.ch',3),(:'ch','Marco B','marco@x.ch',3);
select id as lena from players where email='lena@x.ch' \gset
select id as marco from players where email='marco@x.ch' \gset
update coaches set slot_len = 60, off_day_min = 1 where id = :'ch';
insert into work_days (coach_id, day) values (:'ch', current_date+3);
-- 1. overlap on another court is refused; adjacent is fine
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'ch', current_date+3,'18:00',90,'draft',:'c1');
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'ch', current_date+3,'18:30',60,'draft',:'c2');   -- error: You already have a session then.
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'ch', current_date+3,'19:30',60,'draft',:'c2');   -- ok (adjacent)
select '1 slots' t, count(*) from slots;   -- 2
-- 2. a slot without a court gets a free one (last court c2 is free at 10:00 → c2)
insert into slots (coach_id,day,start_time,duration,status) values (:'ch', current_date+3,'10:00',60,'draft');
select '2 court filled' t, court_id = :'c2' as last_court_used from slots where start_time='10:00';   -- t
update slots set court_id = null where start_time='10:00';   -- error: not null
reset role;
-- desk rents c1 and c2 at 12:00, then a coach slot at 12:00 lands on c3
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
insert into rentals (court_id,day,start_time,duration,name) values (:'c1', current_date+3,'12:00',60,'Meier'),(:'c2', current_date+3,'12:00',60,'Keller');
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into slots (coach_id,day,start_time,duration,status) values (:'ch', current_date+3,'12:00',60,'draft');
select '2 skips rented courts' t, court_id = :'c3' as on_c3 from slots where start_time='12:00';   -- t
select public.release_slots(:'ch') as released;   -- 4
reset role;
-- 3. player requests an off-calendar time that overlaps 18:00–19:30 → refused; a free time → ok, accepted onto a free court
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.request_session(:'ch', current_date+3, '18:45');   -- error: There is already a session at that time
select public.request_session(:'ch', current_date+3, '14:00') as rq \gset
select id as s18 from slots where start_time='18:00' \gset
select public.request_session(:'ch', null, null, 'private', '{}', '{}', :'s18', 1) as rq18 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.request_session(:'ch', null, null, 'private', '{}', '{}', :'s18', 1) as rq18b \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.accept_requests(array[:'rq']::uuid[]) as accepted;   -- 1
select '3 accepted on a court' t, court_id is not null as has_court, status from slots where start_time='14:00';   -- t | booked
-- 4. deleting an offered slot with two requests: both declined and told
delete from slots where id = :'s18';
select '4 requests declined' t, status, decline_reason, slot_id is null as unlinked from booking_requests where id in (:'rq18', :'rq18b') order by status;   -- declined | coach | t ×2
select '4 told' t, count(*), min(text) from notifications where kind='cancelled';   -- 2 | … is no longer offered. Pick another time.
-- deleting a booked session tells the player
delete from slots where start_time='14:00';
select '4 cancelled told' t, text from notifications where kind='cancelled' and player_id=:'lena' and text like 'Your session%';   -- Your session with Hassan on … was cancelled.
reset role;
-- 5. desk can't propose a move onto a time the coach already has (19:30–20:30 exists; propose 10:00 slot → 19:00 on c3)
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select id as s10 from slots where start_time='10:00' \gset
select public.propose_move(:'s10', current_date+3, '19:00', :'c3');   -- error: The coach already has a session then.
select public.propose_move(:'s10', current_date+3, '21:00', :'c3') as mv \gset
select '5 move proposed' t, status from moves where id = :'mv';   -- open
reset role;
-- 6. players never see null courts: every slot has one
select '6 null courts' t, count(*) from slots where court_id is null;   -- 0
