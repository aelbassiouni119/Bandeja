-- 0024: remove_place and request length. Fresh database: supabase/tests/fresh.sh place_removal_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000a','anna@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d2','deskb@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d3','oerlikon@x.ch',now());
select public.add_venue_admin('deskb@x.ch', 'JPadel');
select id as prov_b from providers where name = 'JPadel' \gset
select id as place_b1 from places where provider_id = :'prov_b' \gset
insert into places (provider_id, name, position) values (:'prov_b', 'Oerlikon', 2) returning id as place_b2 \gset
select public.add_venue_admin('oerlikon@x.ch', 'JPadel', 'Oerlikon');
insert into courts (place_id, name) values (:'place_b1', 'B1 Court 1'), (:'place_b2', 'Oerlikon 1') ;
select id as co1 from courts where name = 'Oerlikon 1' \gset
select public.create_coach('anna@x.ch','Anna') as ca \gset
update provider_coaches set provider_id = :'prov_b' where coach_id = :'ca';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into players (coach_id,name,email) values (:'ca','Lena','lena@x.ch');
insert into work_days (coach_id,day) values (:'ca',current_date+3);
reset role;
update players set user_id = '00000000-0000-0000-0000-0000000000a1', provider_id = :'prov_b' where email = 'lena@x.ch';
-- ---------------------------------------------------------------- 1. request length
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.request_session(:'ca', current_date+3, '18:00', 'private', '{}', '{}', null, 1, null, :'place_b2', 60) as r1 \gset
select '1 request stores 60' t, duration = 60 as ok from booking_requests where id = :'r1';
select '1 odd length refused' t, public.request_session(:'ca', current_date+3, '20:00', 'private', '{}', '{}', null, 1, null, :'place_b2', 45);  -- error
select '1 120 past closing refused' t, public.request_session(:'ca', current_date+3, '22:00', 'private', '{}', '{}', null, 1, null, :'place_b2', 120);  -- error
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.accept_requests(array[:'r1'::uuid]);
select '1 session is 60 long' t, duration = 60 as ok from slots where request_id = :'r1';
reset role;
-- ---------------------------------------------------------------- 2. remove place
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
select '2 place desk may not remove' t, public.remove_place(:'place_b2');   -- error
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select '2 refused while a session is upcoming' t, public.remove_place(:'place_b2');   -- error
reset role;
update slots set day = current_date - 10 where request_id = :'r1';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select '2 refused while past sessions exist' t, public.remove_place(:'place_b2');   -- error
reset role;
delete from slots where request_id = :'r1';
insert into rentals (court_id, day, start_time, duration, name) values (:'co1', current_date - 5, '10:00', 60, 'Old rental');
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select '2 removed once nothing is planned' t, public.remove_place(:'place_b2');
reset role;
select '2 place gone' t, count(*) = 0 as ok from places where id = :'place_b2';
select '2 court gone' t, count(*) = 0 as ok from courts where id = :'co1';
select '2 request kept without place' t, count(*) = 1 as ok from booking_requests where id = :'r1' and place_id is null;
select '2 place desk login gone' t, count(*) = 0 as ok from venue_admins where email = 'oerlikon@x.ch';
select '2 other place stays' t, count(*) = 1 as ok from places where id = :'place_b1';
