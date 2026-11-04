-- Tournaments (0017). Fresh database: supabase/tests/fresh.sh tournaments_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000a','anna@x.ch',now()),
 ('00000000-0000-0000-0000-00000000000b','bruno@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a2','marco@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a3','nora@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a4','omar@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000b1','paul@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d1','deska@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d2','deskb@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d3','placea2@x.ch',now());
select public.add_venue_admin('deska@x.ch');
select public.add_venue_admin('deskb@x.ch', 'JPadel');
select id as prov_a from providers where name = 'Bandeja' \gset
select id as prov_b from providers where name = 'JPadel' \gset
update providers set country = 'DE' where id = :'prov_b';
select id as place_a1 from places where provider_id = :'prov_a' \gset
insert into places (provider_id, name, position) values (:'prov_a', 'A2', 2) returning id as place_a2 \gset
select public.add_venue_admin('placea2@x.ch', 'Bandeja', 'A2');
insert into courts (place_id, name, position) values (:'place_a2', 'A2 Court 1', 1), (:'place_a2', 'A2 Court 2', 2);
select id as place_b1 from places where provider_id = :'prov_b' \gset
insert into courts (place_id, name) values (:'place_b1', 'B Court 1');
select public.create_coach('anna@x.ch','Anna') as ca \gset
select public.create_coach('bruno@x.ch','Bruno') as cb \gset
update provider_coaches set provider_id = :'prov_b' where coach_id = :'cb';
insert into players (coach_id,name,email,level,user_id) values
 (:'ca','Lena H','lena@x.ch',4,'00000000-0000-0000-0000-0000000000a1'),
 (:'ca','Marco B','marco@x.ch',2,'00000000-0000-0000-0000-0000000000a2'),
 (:'ca','Nora F','nora@x.ch',5,'00000000-0000-0000-0000-0000000000a3'),
 (:'ca','Omar O','omar@x.ch',3,'00000000-0000-0000-0000-0000000000a4'),
 (:'cb','Paul P','paul@x.ch',3,'00000000-0000-0000-0000-0000000000b1');
-- ---------------------------------------------------------------- 1. profiles
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.ensure_competitor() as lena \gset
select '1 lena seeded from level 4' t, rating, country, tag ~ '^LEN-[0-9]{3}$' as tag_ok, matches_played from competitors where id = :'lena';   -- 1150.00 | CH | t | 0
select '1 same again' t, public.ensure_competitor() = :'lena' as ok;
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.ensure_competitor() as anna \gset
select '1 coach seeded at 1000' t, rating, tag ~ '^ANN-[0-9]{3}$' as tag_ok from competitors where id = :'anna';   -- 1000.00 | t
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.ensure_competitor() as marco \gset
select '1 marco level 2 → 850' t, rating from competitors where id = :'marco';   -- 850.00
select '1 marco finds lena by tag' t, name from public.find_competitor((select tag from competitor_cards where id = :'lena'));   -- Lena H
select '1 marco cannot read lenas row' t, count(*) from competitors where id = :'lena';   -- 0
select '1 but sees her card' t, count(*) from competitor_cards where id = :'lena';        -- 1
select public.set_my_region('CH', 'Zürich');
select '1 city set' t, city from competitors where id = :'marco';                           -- Zürich
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a3';
select public.ensure_competitor() as nora \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a4';
select public.ensure_competitor() as omar \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b1';
select public.ensure_competitor() as paul \gset
select '1 paul is DE via his provider' t, country from competitors where id = :'paul';     -- DE
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.set_provider_region(:'prov_b', 'AT', null);                                  -- ERROR: Only the desk can change that.
select public.set_provider_region(:'prov_a', 'CH', 'Zürich');
select '1 provider city' t, city from providers where id = :'prov_a';                      -- Zürich
reset role;
-- ---------------------------------------------------------------- 2. the desk creates tournaments; who sees them
select id as ca1 from courts where name = 'Court 1' \gset
select id as ca2 from courts where name = 'Court 2' \gset
select id as a21 from courts where name = 'A2 Court 1' \gset
select id as cb1 from courts where name = 'B Court 1' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.create_tournament(:'prov_a', :'place_a1', 'Autumn Open', array[current_date+14, current_date+15], '09:00', '13:00', array[:'ca1'::uuid, :'ca2'::uuid], 60, 3, 6, true, now() + interval '7 days',
  '[{"name":"Division 1","min":1100,"max":2000,"pairs":4},{"name":"Division 2","min":0,"max":1100,"pairs":4}]') as t1 \gset
select '2 draft' t, status, cardinality(days) as days, cardinality(court_ids) as courts from tournaments where id = :'t1';   -- draft | 2 | 2
select '2 two divisions' t, string_agg(name, ',' order by position) from divisions where tournament_id = :'t1';   -- Division 1,Division 2
select public.create_tournament(:'prov_a', :'place_a1', 'Bad courts', array[current_date+20], '09:00', '13:00', array[:'cb1'::uuid], 60, 3, 6, true, now() + interval '7 days', '[{"name":"D","min":0,"max":9999,"pairs":4}]');   -- ERROR: Every court must be at that place.
select public.create_tournament(:'prov_a', :'place_a1', 'Bad hours', array[current_date+20], '13:00', '09:00', array[:'ca1'::uuid], 60, 3, 6, true, now() + interval '7 days', '[{"name":"D","min":0,"max":9999,"pairs":4}]');   -- ERROR: The day must end after it starts.
select public.create_tournament(:'prov_a', :'place_a1', 'No div', array[current_date+20], '09:00', '13:00', array[:'ca1'::uuid], 60, 3, 6, true, now() + interval '7 days', '[]');   -- ERROR: Add at least one division.
select public.create_tournament(:'prov_b', :'place_b1', 'Not mine', array[current_date+20], '09:00', '13:00', array[:'cb1'::uuid], 60, 3, 6, true, now() + interval '7 days', '[{"name":"D","min":0,"max":9999,"pairs":4}]');   -- ERROR: Not your place.
reset role;
-- a draft is invisible to players; published is visible in CH only
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '2 lena sees no draft' t, count(*) from tournaments;                 -- 0
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.publish_tournament(:'t1');
select '2 open' t, status from tournaments where id = :'t1';                -- open
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '2 lena sees it' t, name from tournaments;                           -- Autumn Open
select '2 and its divisions' t, count(*) from divisions;                    -- 2
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b1';
select '2 paul (DE) sees nothing' t, count(*) from tournaments;             -- 0
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select '2 desk B sees nothing' t, count(*) from tournaments;                -- 0
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
select '2 place A2 admin sees the published one like anyone in CH' t, count(*) from tournaments;  -- 1
select public.create_tournament(:'prov_a', :'place_a1', 'Nope', array[current_date+20], '09:00', '13:00', array[:'ca1'::uuid], 60, 3, 6, true, now() + interval '7 days', '[{"name":"D","min":0,"max":9999,"pairs":4}]');   -- ERROR: Not your place.
select public.create_tournament(:'prov_a', :'place_a2', 'A2 Cup', array[current_date+30], '09:00', '12:00', array[:'a21'::uuid], 60, 1, 6, false, now() + interval '7 days', '[{"name":"D","min":0,"max":9999,"pairs":3}]') as t2 \gset
select '2 place admin creates at own place' t, count(*) from tournaments;   -- 2
select public.delete_tournament(:'t2');
select '2 draft deleted' t, count(*) from tournaments;                      -- 1
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.update_tournament(:'t1', 'Autumn Open', array[current_date+14, current_date+15], '09:00', '13:00', array[:'ca1'::uuid, :'ca2'::uuid], 60, 3, 6, true, now() + interval '7 days', null);   -- ERROR: Only a draft can be edited.
reset role;
-- ---------------------------------------------------------------- 3. registering as a pair
select id as div1 from divisions where tournament_id = :'t1' and position = 1 \gset
select id as div2 from divisions where tournament_id = :'t1' and position = 2 \gset
select tag as tag_lena from competitors where id = :'lena' \gset
select tag as tag_marco from competitors where id = :'marco' \gset
select tag as tag_nora from competitors where id = :'nora' \gset
select tag as tag_omar from competitors where id = :'omar' \gset
select tag as tag_anna from competitors where id = :'anna' \gset
select tag as tag_paul from competitors where id = :'paul' \gset
-- Lena (1150) + Nora (1300): division 1 ok; Lena + Marco (850): Marco below the floor
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.register_pair(:'div1', :'tag_lena');                 -- ERROR: Pick someone else as your partner.
select public.register_pair(:'div1', 'ZZZ-999');                   -- ERROR: No player with that ID.
select public.register_pair(:'div1', :'tag_marco');                -- ERROR: Marco B needs 1100 points for Division 1.
select public.register_pair(:'div2', :'tag_nora');                 -- ERROR: Your rating is above 1100. Pick a higher division.  (average 1225)
select public.register_pair(:'div1', :'tag_nora') as e1 \gset
select '3 pending' t, status from entries where id = :'e1';         -- pending
select public.register_pair(:'div2', :'tag_omar');                 -- ERROR: You are already in this tournament.
reset role;
select '3 nora was told' t, count(*) from notifications where kind = 'tourney_invite' and player_id = (select id from players where email = 'nora@x.ch');   -- 1
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.answer_entry(:'e1', true);                           -- ERROR: Only the invited partner can answer.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a3';
select public.answer_entry(:'e1', true);
select '3 accepted' t, status from entries where id = :'e1';        -- accepted
reset role;
select '3 lena was told' t, count(*) from notifications where kind = 'tourney_answer' and player_id = (select id from players where email = 'lena@x.ch');   -- 1
-- Anna (coach, 1000) + Omar (1000) in division 2 (ceiling 1100): ok. Paul from DE cannot see it.
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.register_pair(:'div2', :'tag_omar') as e2 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a4';
select public.answer_entry(:'e2', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b1';
select public.register_pair(:'div2', :'tag_omar');                 -- ERROR: Registration is closed.
reset role;
-- expiry: a pending invite older than 48 h drops the entry and tells the registering player
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-0000000000a5','rita@x.ch',now()), ('00000000-0000-0000-0000-0000000000a6','sven@x.ch',now());
insert into players (coach_id,name,email,level,user_id) values (:'ca','Rita R','rita@x.ch',3,'00000000-0000-0000-0000-0000000000a5'), (:'ca','Sven S','sven@x.ch',3,'00000000-0000-0000-0000-0000000000a6');
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select public.ensure_competitor() as rita \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a6';
select public.ensure_competitor() as sven \gset
select tag as tag_sven from competitors where id = :'sven' \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select public.register_pair(:'div2', :'tag_sven') as e3 \gset
reset role;
update entries set hold_until = now() - interval '1 hour' where id = :'e3';
select public.expire_entries(:'t1');
select '3 expired' t, status from entries where id = :'e3';         -- expired
select '3 rita was told' t, count(*) from notifications where kind = 'tourney_dropped' and player_id = (select id from players where email = 'rita@x.ch');   -- 1
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a6';
select public.answer_entry(:'e3', true);                           -- ERROR: That invitation has expired.
reset role;
-- Rita registers again with Sven; Sven accepts; withdraw and re-register
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select public.register_pair(:'div2', :'tag_sven') as e4 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a6';
select public.answer_entry(:'e4', true);
reset role;
select '3 division 2 has 2 pairs' t, count(*) from entries where division_id = :'div2' and status = 'accepted';   -- 2
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a6';
select public.withdraw_entry(:'e4');
select '3 withdrawn' t, status from entries where id = :'e4';       -- withdrawn
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select public.register_pair(:'div2', :'tag_sven') as e5 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a6';
select public.answer_entry(:'e5', true);
reset role;
-- ---------------------------------------------------------------- 4. generating matches: round robin, scheduled on free courts, blocking them
-- fill division 1 to 4 pairs with new CH players around 1225
do $$ declare i int; begin
  for i in 1..6 loop
    insert into auth.users (id,email,email_confirmed_at) values (('00000000-0000-0000-0000-0000000000c' || i)::uuid, 'c' || i || '@x.ch', now());
    insert into players (coach_id,name,email,level,user_id) select id, 'C' || i || ' Player', 'c' || i || '@x.ch', 4.5, ('00000000-0000-0000-0000-0000000000c' || i)::uuid from coaches where email = 'anna@x.ch';
  end loop; end $$;
do $$ declare i int; begin
  for i in 1..6 loop
    perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c' || i, true);
    perform public.ensure_competitor();
  end loop; end $$;
reset request.jwt.claim.sub;
select tag as tag_c2 from competitors c join auth.users u on u.id = c.user_id where u.email = 'c2@x.ch' \gset
select tag as tag_c4 from competitors c join auth.users u on u.id = c.user_id where u.email = 'c4@x.ch' \gset
select tag as tag_c6 from competitors c join auth.users u on u.id = c.user_id where u.email = 'c6@x.ch' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
select public.register_pair(:'div1', :'tag_c2') as e6 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c2';
select public.answer_entry(:'e6', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.register_pair(:'div1', :'tag_c4') as e7 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c4';
select public.answer_entry(:'e7', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c5';
select public.register_pair(:'div1', :'tag_c6') as e8 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c6';
select public.answer_entry(:'e8', true);
reset role;
select '4 division 1 full' t, count(*) from entries where division_id = :'div1' and status = 'accepted';   -- 4
-- a fifth pair: Anna's friends, both 1225 → the division is full
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-0000000000c7','c7@x.ch',now()), ('00000000-0000-0000-0000-0000000000c8','c8@x.ch',now());
insert into players (coach_id,name,email,level,user_id) values (:'ca','C7 Player','c7@x.ch',4.5,'00000000-0000-0000-0000-0000000000c7'), (:'ca','C8 Player','c8@x.ch',4.5,'00000000-0000-0000-0000-0000000000c8');
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c8';
select public.ensure_competitor() as c8 \gset
select tag as tag_c8 from competitors where id = :'c8' \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c7';
select public.register_pair(:'div1', :'tag_c8');     -- ERROR: Division 1 is full.
reset role;
-- a rental sits on Court 1 at 09:00 on day 1: the generator must not use that slot
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
insert into rentals (court_id,day,start_time,duration,name) values (:'ca1', current_date+14, '09:00', 60, 'Early bird');
select public.generate_matches(:'t1');               -- ERROR: Close registration first.
select public.close_registration(:'t1');
select public.generate_matches(:'t1');
select '4 generated' t, status from tournaments where id = :'t1';   -- generated
select '4 six matches in division 1' t, count(*) from matches where division_id = :'div1';   -- 6
select '4 one match in division 2' t, count(*) from matches where division_id = :'div2';     -- 1
select '4 no pair twice in a slot' t, count(*) from (
  select m.day, m.start_time, e from matches m, unnest(array[m.entry_a, m.entry_b]) e where m.tournament_id = :'t1' group by 1,2,3 having count(*) > 1) x;   -- 0
select '4 rental slot avoided' t, count(*) from matches where tournament_id = :'t1' and court_id = :'ca1' and day = current_date+14 and start_time = '09:00';   -- 0
select '4 blocks match the matches' t, count(*) = (select count(*) from matches where tournament_id = :'t1') as ok from tournament_blocks where tournament_id = :'t1';
select '4 all inside the hours' t, bool_and(start_time >= '09:00' and start_time::interval + make_interval(mins => duration) <= '13:00'::interval) from matches where tournament_id = :'t1';   -- t
select '4 every match has a court of the tournament' t, bool_and(court_id = any(array[:'ca1'::uuid, :'ca2'::uuid])) from matches where tournament_id = :'t1';   -- t
-- the blocked time refuses a rental and a session
insert into rentals (court_id,day,start_time,duration,name) select court_id, day, start_time, 60, 'Clash' from matches where tournament_id = :'t1' limit 1;   -- ERROR: That court is taken then by a tournament match.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into slots (coach_id,day,start_time,duration,status,court_id) select :'ca', day, start_time, 60, 'draft', court_id from matches where tournament_id = :'t1' limit 1;   -- ERROR: That court is taken then by a tournament match.
select '4 coach sees the blocks as busy' t, count(*) > 0 as ok from court_busy_times where kind = 'tournament';
reset role;
select '4 players were told' t, count(*) from notifications where kind = 'tourney_matches';   -- 11 (12 competitors in play, Anna the coach has no player inbox)
-- a tournament with too little court time refuses instead of half-scheduling
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.create_tournament(:'prov_a', :'place_a1', 'Tiny', array[current_date+21], '09:00', '10:00', array[:'ca2'::uuid], 60, 1, 6, false, now() + interval '7 days', '[{"name":"D","min":0,"max":9999,"pairs":4}]') as t3 \gset
select public.publish_tournament(:'t3');
select id as div3 from divisions where tournament_id = :'t3' \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
select public.register_pair(:'div3', :'tag_c2') as e9 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c2';
select public.answer_entry(:'e9', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.register_pair(:'div3', :'tag_c4') as e10 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c4';
select public.answer_entry(:'e10', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c5';
select public.register_pair(:'div3', :'tag_c6') as e11 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c6';
select public.answer_entry(:'e11', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.close_registration(:'t3');
select public.generate_matches(:'t3');               -- ERROR: Not enough court time: 3 matches need 3 slots, there is 1. Add a day, a court or shorten the matches.
select '4 tiny still closed, nothing scheduled' t, status, (select count(*) from matches where tournament_id = :'t3') as n from tournaments where id = :'t3';   -- closed | 0
reset role;
-- ---------------------------------------------------------------- 5. review fixes
-- a partner from another country is refused; a late answer expires the entry (no raise-rollback); deadline respected by answer
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.create_tournament(:'prov_a', :'place_a1', 'Winter Cup', array[current_date+40], '09:00', '15:00', array[:'ca1'::uuid, :'ca2'::uuid], 60, 3, 6, true, now() + interval '7 days', '[{"name":"Open","min":0,"max":9999,"pairs":2}]') as t4 \gset
select public.publish_tournament(:'t4');
select id as div4 from divisions where tournament_id = :'t4' \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.register_pair(:'div4', :'tag_paul');                 -- ERROR: Paul P plays in another country.
select public.register_pair(:'div4', :'tag_nora') as e12 \gset
reset role;
update entries set hold_until = now() - interval '1 minute' where id = :'e12';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a3';
select '5 late answer returns expired' t, public.answer_entry(:'e12', true);   -- expired
reset role;
select '5 entry really expired' t, status from entries where id = :'e12';      -- expired
select '5 marco was told' t, count(*) from notifications where kind = 'tourney_dropped' and player_id = (select id from players where email = 'marco@x.ch');   -- 1
-- tidy_entries from the client expires only what is due and only what I may see
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.register_pair(:'div4', :'tag_nora') as e13 \gset
select public.tidy_entries();
select '5 tidy keeps a fresh invite' t, status from entries where id = :'e13';   -- pending
reset role;
-- the division lock: two pairs fill it, a third is refused even when the count was read before (sequential here; the lock is the point)
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a3';
select public.answer_entry(:'e13', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select public.register_pair(:'div4', :'tag_sven') as e14 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a6';
select public.answer_entry(:'e14', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c7';
select public.register_pair(:'div4', :'tag_c8');                   -- ERROR: Open is full.
reset role;
-- names for tournaments I may see but whose provider is not mine
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-0000000000e1','pia@x.ch',now());
select public.add_venue_admin('zdesk@x.ch', 'Zpadel');
select id as prov_z from providers where name = 'Zpadel' \gset
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-0000000000e0','zcoach@x.ch',now());
reset request.jwt.claim.sub;
select public.create_coach('zcoach@x.ch','Zed') as cz \gset
update provider_coaches set provider_id = :'prov_z' where coach_id = :'cz';
insert into players (coach_id,name,email,level,user_id) values (:'cz','Pia Z','pia@x.ch',3,'00000000-0000-0000-0000-0000000000e1');
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000e1';
select '5 pia sees CH tournaments' t, count(*) > 0 as ok from tournaments;
select '5 pia reads no foreign providers directly' t, count(*) from providers where id = :'prov_a';   -- 0
select '5 but gets their names' t, count(*) > 0 as ok from public.tournament_names() where kind = 'provider' and id = :'prov_a';
select '5 and the courts' t, count(*) from public.tournament_names() where kind = 'court' and id in (:'ca1', :'ca2');   -- 2
reset role;
-- a draft at the other place is hidden from a place-tied admin
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.create_tournament(:'prov_a', :'place_a1', 'Secret draft', array[current_date+50], '09:00', '12:00', array[:'ca1'::uuid], 60, 1, 6, false, now() + interval '7 days', '[{"name":"D","min":0,"max":9999,"pairs":4}]') as t5 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
select '5 place admin sees no foreign draft' t, count(*) from tournaments where id = :'t5';   -- 0
select public.publish_tournament(:'t5');                            -- ERROR: Not your tournament.
select public.generate_matches(:'t5');                              -- ERROR: Not your tournament.
reset role;
-- pending entries left at generation are dropped and told
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.create_tournament(:'prov_a', :'place_a1', 'Spring', array[current_date+60], '09:00', '15:00', array[:'ca1'::uuid, :'ca2'::uuid], 60, 1, 6, false, now() + interval '7 days', '[{"name":"D","min":0,"max":9999,"pairs":4}]') as t6 \gset
select public.publish_tournament(:'t6');
select id as div6 from divisions where tournament_id = :'t6' \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
select public.register_pair(:'div6', :'tag_c2') as e15 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c2';
select public.answer_entry(:'e15', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.register_pair(:'div6', :'tag_c4') as e16 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c4';
select public.answer_entry(:'e16', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c5';
select public.register_pair(:'div6', :'tag_c6') as e17 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.close_registration(:'t6');
select public.generate_matches(:'t6');
select '5 unanswered invite dropped at generation' t, status from entries where id = :'e17';   -- dropped
reset role;
select '5 c5 was told' t, count(*) from notifications where kind = 'tourney_dropped' and player_id = (select id from players where email = 'c5@x.ch');   -- 1
-- ---------------------------------------------------------------- 6. invitations never block anyone
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.create_tournament(:'prov_a', :'place_a1', 'Summer', array[current_date+70], '09:00', '15:00', array[:'ca1'::uuid, :'ca2'::uuid], 60, 1, 6, false, now() + interval '7 days', '[{"name":"D","min":0,"max":9999,"pairs":2}]') as t7 \gset
select public.publish_tournament(:'t7');
select id as div7 from divisions where tournament_id = :'t7' \gset
reset role;
-- c1 and c3 both invite Lena; Lena registers her own pair with Nora anyway, which declines both invites
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
select public.register_pair(:'div7', :'tag_lena') as e18 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.register_pair(:'div7', :'tag_lena') as e19 \gset
reset role;
select '6 two invites to lena' t, count(*) from entries where division_id = :'div7' and p2 = :'lena' and status = 'pending';   -- 2
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.register_pair(:'div7', :'tag_nora') as e20 \gset
reset role;
select '6 lenas own pair pending' t, status from entries where id = :'e20';                                   -- pending
select '6 both invites declined' t, count(*) from entries where id in (:'e18', :'e19') and status = 'declined';   -- 2
-- pending invites do not fill a division: c5 invites c6 and c7 invites c8 (2 pending) while Lena+Nora is pending too
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c5';
select public.register_pair(:'div7', :'tag_c6') as e21 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c7';
select public.register_pair(:'div7', :'tag_c8') as e22 \gset
reset role;
select '6 three pending, none blocked' t, count(*) from entries where division_id = :'div7' and status = 'pending';   -- 3
-- the first two to accept take the spots; the third is told it is full
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a3';
select '6 nora accepts' t, public.answer_entry(:'e20', true);   -- accepted
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c6';
select '6 c6 accepts' t, public.answer_entry(:'e21', true);     -- accepted
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c8';
select '6 c8 too late' t, public.answer_entry(:'e22', true);    -- full
reset role;
select '6 late pair declined' t, status from entries where id = :'e22';   -- declined
-- a player with a pending invite can still be invited by someone else, and an accepted player cannot
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
select public.register_pair(:'div7', :'tag_nora');              -- ERROR: Nora F is already in this tournament.
reset role;
-- ---------------------------------------------------------------- 7. scores: report, confirm, dispute, desk override
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.create_tournament(:'prov_a', :'place_a1', 'Points Cup', array[current_date+80], '09:00', '11:00', array[:'ca1'::uuid, :'ca2'::uuid], 60, 3, 6, true, now() + interval '7 days', '[{"name":"Open","min":0,"max":9999,"pairs":2}]') as t8 \gset
select public.publish_tournament(:'t8');
reset role;
select id as div8 from divisions where tournament_id = :'t8' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.register_pair(:'div8', :'tag_nora') as e23 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a3';
select public.answer_entry(:'e23', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.register_pair(:'div8', :'tag_omar') as e24 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a4';
select public.answer_entry(:'e24', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.close_registration(:'t8');
select '7 one match' t, public.generate_matches(:'t8');                      -- 1
reset role;
select id as m8 from matches where tournament_id = :'t8' \gset
-- not played yet
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.report_score(:'m8', '[[6,4],[6,3]]');                          -- ERROR: The match has not started yet.
reset role;
update matches set day = current_date - 1 where id = :'m8';
update tournament_blocks set day = current_date - 1 where match_id = :'m8';
-- bad scores
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.report_score(:'m8', '"6-4"');                                  -- ERROR: A score needs sets like [[6,4],[6,3]].
select public.report_score(:'m8', '[[6,4]]');                                -- ERROR: Best of 3 has two or three sets.
select public.report_score(:'m8', '[[6,5],[6,3]]');                          -- ERROR: Set 1: a set ends at 6 games with two clear, or 7-6 with the tie-break.
select public.report_score(:'m8', '[[8,6],[6,3]]');                          -- ERROR: Set 1: ...
select public.report_score(:'m8', '[[6,4],[3,6]]');                          -- ERROR: Nobody won two sets.
select public.report_score(:'m8', '[[6,4],[6,3],[6,2]]');                    -- ERROR: The match ended after two sets.
select public.report_score(:'m8', '[[6,4],[3,6],[15,2]]');                   -- ERROR: Set 3: ...
select public.report_score(:'m8', '[[6.5,4],[6,3]]');                        -- ERROR: A score needs sets like [[6,4],[6,3]].
select public.report_score(:'m8', '[[6,4],[3,6],[10,8]]') ;                  -- ok: super tie-break decides (re-reported below)
reset role;
-- an outsider cannot report
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
select public.report_score(:'m8', '[[6,4],[6,3]]');                          -- ERROR: Not your match.
reset role;
-- lena reports a win 6-4 6-3
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.report_score(:'m8', '[[6,4],[6,3]]');
select '7 reported' t, status, winner = :'e23' as lena_won, reported_by = :'lena' as by_lena from matches where id = :'m8';   -- reported | t | t
select public.confirm_score(:'m8', true);                                    -- ERROR: The other pair confirms.
reset role;
select '7 opponents told' t, count(*) from notifications where kind = 'tourney_score' and ref_id = :'m8';   -- 4 (two reports × two opponents)
-- marco disputes, then omar confirms after lena re-reports
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.confirm_score(:'m8', false, 'It was 7-6 in the second');
reset role;
select '7 disputed' t, status, note from matches where id = :'m8';          -- reported | It was 7-6 in the second
select '7 reporter told' t, count(*) from notifications where kind = 'tourney_score' and player_id = (select id from players where email = 'lena@x.ch');   -- 1
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.report_score(:'m8', '[[6,4],[6,3]]');
reset role;
select '7 same score keeps the dispute' t, note is not null as ok from matches where id = :'m8';   -- t
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.report_score(:'m8', '[[6,4],[7,6]]');
reset role;
select '7 new score clears the note' t, note is null as ok, score::text from matches where id = :'m8';   -- t | [[6, 4], [7, 6]]
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a4';
select public.confirm_score(:'m8', true);
reset role;
select '7 confirmed' t, status, confirmed_by = :'omar' as by_omar from matches where id = :'m8';   -- confirmed | t
-- a player cannot report a confirmed match; the desk can still change it
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.report_score(:'m8', '[[6,4],[6,3]]');                          -- ERROR: That score is confirmed. Ask the desk to change it.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select public.set_score(:'m8', 'void');                                      -- ERROR: Not your tournament.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.set_score(:'m8', 'walkover');                                  -- ERROR: A walkover needs the pair that gets the win.
select public.set_score(:'m8', 'confirmed', '[[6,4],[6,3]]');
select '7 desk set' t, status, score::text, winner = :'e23' as lena_won from matches where id = :'m8';   -- confirmed | [[6, 4], [6, 3]] | t
reset role;
select '7 all four told' t, count(*) from notifications where kind = 'tourney_score' and text like 'The desk set%';   -- 4
-- ---------------------------------------------------------------- 8. closing moves the points
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.close_tournament(:'t1');                                       -- ERROR: 7 matches still need a score.
select public.close_tournament(:'t8') as closed \gset
select '8 players updated' t, :closed as n;                                  -- 4
select '8 finished' t, status from tournaments where id = :'t8';             -- finished
reset role;
-- Lena 1150 & Nora 1300 (avg 1225) beat Marco 850 & Omar 1000 (avg 925) 6-4 6-3:
-- expected 0.849020, margin 1 + 0.5*5/19 = 1.131579, change 32*1.131579*0.150980 = 5.47
select '8 ratings' t, name, rating, matches_played from competitors where id in (:'lena', :'nora', :'marco', :'omar') order by name;
--   Lena H 1155.47 1 | Marco B 844.53 1 | Nora F 1305.47 1 | Omar O 994.53 1
select '8 events' t, count(*), min(before), max(after) from rating_events where tournament_id = :'t8';   -- 4 | 850.00 | 1305.47
select '8 untouched player unchanged' t, rating from competitors where id = :'paul';    -- 1000.00
select '8 players told' t, count(*) from notifications where kind = 'tourney_result';  -- 4
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.close_tournament(:'t8');                                       -- ERROR: That tournament is already closed.
select public.set_score(:'m8', 'void');                                      -- ERROR: That tournament is closed.
reset role;
-- deltas are visible to players of the country; events only to their owner
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select '8 marco sees deltas' t, count(*), min(delta) from public.tournament_deltas(:'t8');   -- 4 | -5.47
select '8 marco sees only his events' t, count(*) from rating_events;                        -- 1
select '8 ranking' t, rank, name, rating from public.country_ranking('CH', 1);               -- 1 Nora F 1305
select '8 my rank' t, public.my_rank() = (select count(*) + 1 from competitor_cards c where c.country = 'CH' and c.rating > 845) as ok;   -- t
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b1';
select '8 paul DE ranking' t, count(*) from public.country_ranking('DE', 100);  -- 1
reset role;
-- walkover and void: Lena & Nora lose by walkover (K still 32, margin 1); the two void matches move nobody
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.create_tournament(:'prov_a', :'place_a1', 'Walkover Cup', array[current_date+90], '09:00', '12:00', array[:'ca1'::uuid, :'ca2'::uuid], 60, 1, 6, false, now() + interval '7 days', '[{"name":"Open","min":0,"max":9999,"pairs":3}]') as t9 \gset
select public.publish_tournament(:'t9');
reset role;
select id as div9 from divisions where tournament_id = :'t9' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.register_pair(:'div9', :'tag_nora') as e25 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a3';
select public.answer_entry(:'e25', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.register_pair(:'div9', :'tag_omar') as e26 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a4';
select public.answer_entry(:'e26', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
select public.register_pair(:'div9', :'tag_c2') as e27 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c2';
select public.answer_entry(:'e27', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.close_registration(:'t9');
select '8 three matches' t, public.generate_matches(:'t9');                  -- 3
select public.set_score((select id from matches where tournament_id = :'t9' and :'e25' in (entry_a, entry_b) and :'e26' in (entry_a, entry_b)), 'walkover', null, :'e26');
select public.set_score((select id from matches where tournament_id = :'t9' and :'e25' in (entry_a, entry_b) and :'e27' in (entry_a, entry_b)), 'void');
select public.set_score((select id from matches where tournament_id = :'t9' and :'e26' in (entry_a, entry_b) and :'e27' in (entry_a, entry_b)), 'void');
select public.close_tournament(:'t9') as closed9 \gset
reset role;
select '8 walkover counted, void not' t, :closed9 as players_updated;         -- 4
-- us (1155.47+1305.47)/2 = 1230.47, them (844.53+994.53)/2 = 919.53, expected 0.8569, change -32*0.8569 = -27.42
select '8 lena after walkover loss' t, rating, matches_played from competitors where id = :'lena';   -- 1128.05 | 2
select '8 marco gains the walkover' t, rating from competitors where id = :'marco';   -- 871.95
select '8 rating = seed + deltas' t, bool_and(c.rating = s.seed + s.sum) from (select competitor_id, (array_agg(before order by seq))[1] as seed, sum(delta) as sum from rating_events group by competitor_id) s join competitors c on c.id = s.competitor_id;   -- t
select '8 events chain' t, count(*) filter (where e.before <> prev.after) as breaks from rating_events e join rating_events prev on prev.competitor_id = e.competitor_id and prev.seq = (select max(seq) from rating_events x where x.competitor_id = e.competitor_id and x.seq < e.seq);   -- 0
-- a no-tie-break tournament takes an advantage set
select '8 advantage set ok' t, public.check_score(1, 6, false, '[[9,7]]');   -- a
select public.check_score(1, 6, false, '[[7,6]]');                           -- ERROR: Set 1: ... two games ahead.
select '8 tie-break 7-6 ok' t, public.check_score(3, 6, true, '[[7,6],[6,4]]');   -- a
select '8 c1 unchanged by void' t, matches_played from competitors c join auth.users u on u.id = c.user_id where u.email = 'c1@x.ch';   -- 0
