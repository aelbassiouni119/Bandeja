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
