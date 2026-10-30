-- Providers and places (0016). Fresh database: supabase/tests/fresh.sh providers_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000a','anna@x.ch',now()),
 ('00000000-0000-0000-0000-00000000000b','bruno@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d1','deska@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d2','deskb@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d3','oerlikon@x.ch',now());
-- ---------------------------------------------------------------- 1. the default provider and place carry the old data
select id as prov_a from providers where name = 'Bandeja' \gset
select id as place_a1 from places where provider_id = :'prov_a' \gset
select '1 five courts under the default place' t, count(*) = 5 as ok from courts where place_id = :'place_a1';
select '1 existing desk admin under the default provider' t, count(*) from venue_admins where provider_id is null;   -- 0
-- a second provider with two places; Anna coaches for A (default), Bruno for B
select public.add_venue_admin('deska@x.ch');
select public.add_venue_admin('deskb@x.ch', 'JPadel');
select id as prov_b from providers where name = 'JPadel' \gset
select id as place_b1 from places where provider_id = :'prov_b' \gset
insert into places (provider_id, name, position) values (:'prov_b', 'Oerlikon', 2) returning id as place_b2 \gset
select public.add_venue_admin('oerlikon@x.ch', 'JPadel', 'Oerlikon');
insert into courts (place_id, name) values (:'place_b1', 'B1 Court 1'), (:'place_b2', 'Oerlikon 1'), (:'place_b2', 'Oerlikon 2');
select public.create_coach('anna@x.ch','Anna') as ca \gset
select public.create_coach('bruno@x.ch','Bruno') as cb \gset
update provider_coaches set provider_id = :'prov_b' where coach_id = :'cb';
select '1 create_coach links to the first provider' t, provider_id = :'prov_a' and status = 'active' as ok from provider_coaches where coach_id = :'ca';
-- ---------------------------------------------------------------- 2. who sees which places and courts
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select '2 desk A sees only A places' t, string_agg(name, ',' order by name) from places;        -- Bandeja
select '2 desk A sees 5 courts' t, count(*) from courts;                                        -- 5
select '2 desk A sees only provider A' t, string_agg(name, ',') from providers;                 -- Bandeja
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select '2 desk B sees both B places' t, string_agg(name, ',' order by name) from places;        -- JPadel,Oerlikon
select '2 desk B sees 3 courts' t, count(*) from courts;                                        -- 3
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
select '2 place admin sees one place' t, string_agg(name, ',') from places;                     -- Oerlikon
select '2 place admin sees 2 courts' t, count(*) from courts;                                   -- 2
select '2 place admin sees provider name' t, string_agg(name, ',') from providers;              -- JPadel
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select '2 bruno sees B places' t, string_agg(name, ',' order by name) from places;              -- JPadel,Oerlikon
select '2 bruno sees own link' t, count(*) from provider_coaches;                               -- 1
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into players (coach_id,name,email) values (:'ca','Lena','lena@x.ch');
reset role;
update players set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'lena@x.ch';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '2 lena (player of A) sees A places' t, string_agg(name, ',') from places;               -- Bandeja
select '2 lena sees 5 courts' t, count(*) from courts;                                          -- 5
select '2 lena busy view limited to A' t, count(*) from court_busy_times where court_id in (select id from courts where place_id <> :'place_a1');   -- 0
reset role;
-- ---------------------------------------------------------------- 3. the desk reads only its own provider
select id as ca1 from courts where name = 'Court 1' \gset
select id as cb1 from courts where name = 'B1 Court 1' \gset
select id as co1 from courts where name = 'Oerlikon 1' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into work_days (coach_id,day) values (:'ca',current_date+3);
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'ca',current_date+3,'18:00',60,'open',:'ca1');
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'18:00',60,'open',:'cb1');
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'19:00',60,'open',:'co1');
reset role;
select id as sa from slots where coach_id = :'ca' \gset
select id as sb from slots where court_id = :'cb1' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select '3 desk A sees its coach only' t, string_agg(name, ',') from coaches;                    -- Anna
select '3 desk A sees A sessions only' t, count(*) from slots;                                  -- 1
select '3 desk A sees A players' t, count(*) from players;                                      -- 1
insert into rentals (court_id,day,start_time,duration,name) values (:'cb1',current_date+3,'20:00',60,'Meier');   -- ERROR: new row violates row-level security policy for table "rentals"
select public.propose_move(:'sb', current_date+3, '20:00', :'ca1', null);                      -- ERROR: Not allowed.
select public.propose_move(:'sa', current_date+3, '20:00', :'cb1', null);                      -- ERROR: That court is not at your place.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
select '3 place admin sees provider coaches' t, string_agg(name, ',') from coaches;             -- Bruno
select '3 place admin sees Oerlikon sessions only' t, count(*) from slots;                     -- 1
insert into rentals (court_id,day,start_time,duration,name) values (:'cb1',current_date+3,'20:00',60,'Meier');   -- ERROR: new row violates row-level security policy for table "rentals"
insert into rentals (court_id,day,start_time,duration,name) values (:'co1',current_date+3,'20:00',60,'Meier');
select '3 place admin rents at own place' t, count(*) from rentals;                            -- 1
select '3 place admin moves within own place' t, public.propose_move((select id from slots where court_id = :'co1'), current_date+3, '21:00', :'co1', null) is not null as ok;
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select '3 desk B sees both places sessions' t, count(*) from slots;                            -- 2
select '3 desk B sees the Oerlikon move' t, count(*) from moves;                               -- 1
reset role;
