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
