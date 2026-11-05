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
-- ---------------------------------------------------------------- 4. the desk adds coaches; a coach at two providers; removal cancels only here
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-00000000000c','carla@x.ch',now());
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.add_coach_to_provider(:'prov_a', 'Carla@X.ch ', 'Carla C') as cc \gset
select '4 new coach linked active to A' t, status from provider_coaches where coach_id = :'cc' and provider_id = :'prov_a';   -- active
select '4 new coach has account linked' t, user_id is not null as ok from coaches where id = :'cc';
select public.add_coach_to_provider(:'prov_a', 'carla@x.ch');                          -- ERROR: That coach is already here.
select public.add_coach_to_provider(:'prov_a', 'lena@x.ch', 'Lena');                   -- ERROR: That email belongs to a player. One email is either a coach or a player.
select public.add_coach_to_provider(:'prov_a', 'deska@x.ch', 'Desk');                  -- ERROR: That email belongs to the desk.
select public.add_coach_to_provider(:'prov_a', 'new@x.ch');                            -- ERROR: Enter their name.
select public.add_coach_to_provider(:'prov_b', 'x@x.ch', 'X Y');                       -- ERROR: Only the desk can add coaches.
-- Bruno (coach at B) is added by A: invited, not active
select public.add_coach_to_provider(:'prov_a', 'bruno@x.ch') as cb2 \gset
select '4 existing coach is invited' t, status from provider_coaches where coach_id = :'cb' and provider_id = :'prov_a';   -- invited
select '4 desk A sees bruno by name while invited' t, count(*) from coaches where id = :'cb';     -- 1
select '4 but none of his players yet' t, count(*) from players where coach_id = :'cb';   -- 0
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
select public.add_coach_to_provider(:'prov_b', 'y@x.ch', 'Y Z');                       -- ERROR: Only the desk can add coaches.
reset role;
-- Bruno sees the invitation and accepts
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select '4 bruno sees the invitation' t, string_agg(p.name, ',') from provider_coaches pc join providers p on p.id = pc.provider_id where pc.status = 'invited';   -- Bandeja
select public.accept_provider(:'prov_a');
select '4 bruno active at both' t, count(*) from provider_coaches where coach_id = :'cb' and status = 'active';   -- 2
select '4 bruno sees A courts now' t, count(*) from courts where place_id = :'place_a1';   -- 5
-- same time at A and B is refused (coach-wide rule)
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'19:00',60,'open',:'ca1');   -- ERROR: You already have a session then.
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'10:00',60,'open',:'ca1');
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select '4 desk A sees bruno now' t, count(*) from coaches where id = :'cb';             -- 1
select '4 desk A sees only bruno A sessions' t, count(*) from slots where coach_id = :'cb';   -- 1
reset role;
-- removal from A: only the A session goes, with a notice path; B sessions stay
insert into players (coach_id,name,email) values (:'cb','Pia','pia@x.ch') returning id as pia \gset
update slots set status = 'booked', booked_by = :'pia' where coach_id = :'cb' and court_id = :'ca1';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select '4 remove cancels one session' t, public.remove_coach_from_provider(:'prov_a', :'cb');   -- 1
reset role;
select '4 pia was told' t, count(*) from notifications where player_id = :'pia' and kind = 'cancelled';   -- 1
select '4 bruno B sessions intact' t, count(*) from slots where coach_id = :'cb';          -- 2
select '4 bruno link to A gone' t, count(*) from provider_coaches where coach_id = :'cb';   -- 1
select '4 referrals gone' t, count(*) from pg_proc where proname in ('invite_coach') ;      -- 0
select '4 invited_by gone' t, count(*) from information_schema.columns where table_name = 'coaches' and column_name = 'invited_by';   -- 0
-- a coach declines
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select public.add_coach_to_provider(:'prov_b', 'anna@x.ch');
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.decline_provider(:'prov_b');
select '4 anna declined' t, count(*) from provider_coaches where coach_id = :'ca';         -- 1
select public.accept_provider(:'prov_b');                                                  -- ERROR: No invitation from that provider.
reset role;
-- ---------------------------------------------------------------- 5. places, courts, hours, and where confirmed requests land
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select public.add_place(:'prov_b', 'Altstetten') as place_b3 \gset
select public.add_court(:'place_b3', 'Alt 1') as alt1 \gset
select public.rename_court(:'alt1', 'Altstetten 1');
select '5 court renamed' t, name from courts where id = :'alt1';                          -- Altstetten 1
select public.set_place_hours(:'place_b2', '08:00', '22:00');
select public.set_place_hours(:'place_b2', '22:00', '08:00');                             -- ERROR: Opening time must be before closing time.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
select public.add_place(:'prov_b', 'Nope');                                               -- ERROR: Only the desk can add places.
select public.add_court(:'place_b1', 'Nope');                                             -- ERROR: Not your place.
select public.rename_place(:'place_b2', 'JPadel Oerlikon');
select '5 place admin renamed own place' t, name from places where id = :'place_b2';     -- JPadel Oerlikon
reset role;
-- hours: Oerlikon is 08:00–22:00 now; the 19:00 session and 20:00 rental from earlier survive; new ones are checked
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+5,'07:30',60,'open',:'co1');   -- ERROR: JPadel Oerlikon is open 08:00 to 22:00.
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+5,'21:00',90,'open',:'co1');   -- ERROR: JPadel Oerlikon is open 08:00 to 22:00.
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+5,'21:00',60,'open',:'co1');
reset role;
select '5 old out-of-hours rows kept' t, count(*) from rentals where court_id = :'co1';   -- 1 (the 20:00 rental; the 19:00 session is inside the hours anyway)
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
insert into rentals (court_id,day,start_time,duration,name) values (:'co1',current_date+6,'21:30',60,'Late');   -- ERROR: JPadel Oerlikon is open 08:00 to 22:00.
select public.remove_court(:'co1');                                                       -- ERROR: That court has 3 upcoming sessions or rentals. Move them first.
select public.remove_court((select id from courts where name = 'Oerlikon 2'));
select '5 empty court removed' t, count(*) from courts where name = 'Oerlikon 2';         -- 0
reset role;
-- an off-day request confirmed with p_place lands on a free court of that place
reset request.jwt.claim.sub;
insert into players (coach_id,name,email) values (:'cb','Rolf','rolf@x.ch') returning id as rolf \gset
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-0000000000a2','rolf@x.ch',now());
update players set user_id = '00000000-0000-0000-0000-0000000000a2' where id = :'rolf';
update coaches set off_day_min = 1 where id = :'cb';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.request_session(:'cb', current_date+8, '11:00') as rq \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select public.accept_requests(array[:'rq'::uuid], null, :'place_b3');
select '5 confirmed on the chosen place' t, c.place_id = :'place_b3' as ok from slots s join courts c on c.id = s.court_id where s.request_id = :'rq';
reset role;
-- ---------------------------------------------------------------- 6. review fixes: a coach's sessions stay at their own providers; invited coaches stay private
reset request.jwt.claim.sub;
select id as cb1b from courts where name = 'B1 Court 1' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'ca',current_date+9,'12:00',60,'open',:'cb1b');   -- ERROR: That court is not at one of your providers.
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'ca',current_date+9,'12:00',60,'open',:'ca1');
update slots set court_id = :'cb1b' where coach_id = :'ca' and day = current_date+9;                                              -- ERROR: That court is not at one of your providers.
select '6 anna has no session at B' t, count(*) from slots s join courts c on c.id = s.court_id join places p on p.id = c.place_id where s.coach_id = :'ca' and p.provider_id = :'prov_b';   -- 0
reset role;
-- accept_requests refuses a place or court at a foreign provider
update coaches set off_day_min = 1 where id = :'ca';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.request_session(:'ca', current_date+10, '11:00') as rq2 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.accept_requests(array[:'rq2'::uuid], null, :'place_b3');     -- ERROR: That place is not one of yours.
select public.accept_requests(array[:'rq2'::uuid], :'cb1b', null);         -- ERROR: That court is not at one of your providers.
select public.accept_requests(array[:'rq2'::uuid], null, :'place_a1');
select '6 accepted at own place' t, c.place_id = :'place_a1' as ok from slots s join courts c on c.id = s.court_id where s.request_id = :'rq2';
reset role;
-- a coach removed from a provider whose last court was there gets a court at their own provider when none is given
reset request.jwt.claim.sub;
update coaches set last_court_id = :'ca1' where id = :'cb';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
insert into slots (coach_id,day,start_time,duration,status) values (:'cb',current_date+11,'12:00',60,'draft');
reset role;
select '6 fill picks an own-provider court' t, p.provider_id = :'prov_b' as ok from slots s join courts c on c.id = s.court_id join places p on p.id = c.place_id where s.coach_id = :'cb' and s.day = current_date+11;
-- editing a rental outside new hours without changing its time still works
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
update rentals set paid = true, name = 'Meier', start_time = start_time, duration = duration where court_id = :'co1';
select '6 unchanged time passes the hours guard' t, bool_and(paid) from rentals where court_id = :'co1';   -- t
reset role;
-- an invited coach's row stays private; the desk sees the pending name through pending_coaches
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select public.add_coach_to_provider(:'prov_b', 'anna@x.ch');
select '6 desk B cannot read annas row' t, count(*) from coaches where id = :'ca';                -- 0
select '6 desk B sees anna as pending' t, name from pending_coaches where coach_id = :'ca';        -- Anna
select '6 desk B ticks limited to own coaches' t, count(*) from coach_ticks where coach_id = :'ca';   -- 0
reset role;
-- ---------------------------------------------------------------- 7. a player belongs to one provider; a request names a court
-- Anna coaches for A and B; Lena is her player at A, Mia her player at B
reset role; reset request.jwt.claim.sub;
insert into provider_coaches (provider_id, coach_id, status) values (:'prov_b', :'ca', 'active') on conflict (provider_id, coach_id) do update set status = 'active';
update players set provider_id = :'prov_a' where email = 'lena@x.ch';
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-0000000000a5','mia@x.ch',now());
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into players (coach_id,name,email,provider_id) values (:'ca','Mia','mia@x.ch',:'prov_b');
reset role; reset request.jwt.claim.sub;
update players set user_id = '00000000-0000-0000-0000-0000000000a5' where email = 'mia@x.ch';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
insert into players (coach_id,name,email,provider_id) values (:'cb','Zed','zed@x.ch',:'prov_a');   -- ERROR: You do not coach at that provider.
reset role; reset request.jwt.claim.sub;
select id as oer1 from courts where name = 'Oerlikon 1' \gset
select id as oer2 from courts where name = 'Altstetten 1' \gset
select id as bc1 from courts where name = 'Court 1' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '7 lena sees only A places' t, string_agg(name, ',' order by name) from places;        -- Bandeja
select '7 lena sees provider A' t, string_agg(name, ',' order by name) from providers;        -- Bandeja
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select '7 mia sees the B places' t, string_agg(name, ',' order by name) from places;          -- Altstetten,JPadel,JPadel Oerlikon
select '7 mia sees 3 courts' t, count(*) from courts;                                         -- 3
reset role; reset request.jwt.claim.sub;
-- mia asks for Oerlikon 1 on a work day
insert into work_days (coach_id, day) values (:'ca', current_date + 3) on conflict do nothing;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select public.request_session(:'ca', current_date+3, '10:00', 'private', '{}', '{}', null, 1, :'bc1');   -- ERROR: That court is not at your provider.
select public.request_session(:'ca', current_date+3, '10:00', 'private', '{}', '{}', null, 1, :'oer1') as rq1 \gset
select '7 request carries the court' t, court_id = :'oer1' as ok from booking_requests where id = :'rq1';   -- t
reset role; reset request.jwt.claim.sub;
-- a rental lands on that court first: the coach cannot accept there
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
insert into rentals (court_id,day,start_time,duration,name) values (:'oer1', current_date+3, '10:00', 60, 'Walk-in');
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.accept_requests(array[:'rq1'::uuid]);   -- ERROR: Oerlikon 1 is taken at 10:00 now. Pick another court.
select '7 accepted on another court' t, public.accept_requests(array[:'rq1'::uuid], :'oer2');   -- 1
select '7 slot on Altstetten 1' t, court_id = :'oer2' as ok from slots where request_id = :'rq1';   -- t
reset role; reset request.jwt.claim.sub;
-- without a clash the requested court is used
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select public.request_session(:'ca', current_date+3, '12:00', 'private', '{}', '{}', null, 1, :'oer1') as rq2 \gset
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select '7 accepted on the requested court' t, public.accept_requests(array[:'rq2'::uuid]);   -- 1
select '7 slot on Oerlikon 1' t, court_id = :'oer1' as ok from slots where request_id = :'rq2';   -- t
-- a slot anna offers at A is not for mia
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'ca', current_date+4, '09:00', 60, 'open', :'bc1') returning id as sa \gset
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select public.request_session(:'ca', null, null, 'private', '{}', '{}', :'sa', 1);   -- ERROR: That session is at another provider.
update players set provider_id = :'prov_a' where email = 'mia@x.ch';            -- ERROR: Only your coach can change that
reset role; reset request.jwt.claim.sub;
-- the desk removes anna from B: mia has no provider until anna picks one, and sees anna's remaining places
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select '7 anna removed from B' t, public.remove_coach_from_provider(:'prov_b', :'ca') >= 0 as ok;   -- t
reset role; reset request.jwt.claim.sub;
select '7 mia keeps her provider' t, provider_id = :'prov_b' as ok from players where email = 'mia@x.ch';   -- t
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select '7 mia sees no place until her coach has one there' t, count(*) from places;    -- 0
reset role; reset request.jwt.claim.sub;
-- ---------------------------------------------------------------- 8. a club registers itself; the main admin invites place desks
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-0000000000e1','owner@z.ch',now()), ('00000000-0000-0000-0000-0000000000e2','front@z.ch',now());
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.register_provider('Lena Club', 'CH');                     -- ERROR: That email belongs to a player. One email is one role.
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000e1';
select public.register_provider('Z', 'CH');                             -- ERROR: Enter the club's name.
select public.register_provider('Zpadel Club', 'Switzerland');          -- ERROR: Pick a country.
select public.register_provider('Zpadel Club', 'ch', ' Bern ') as prov_z \gset
select '8 main admin of the new club' t, public.is_provider_admin(:'prov_z') as ok, public.is_main_admin() as main;   -- t | t
select '8 club has region' t, country, city from providers where id = :'prov_z';                                     -- CH | Bern
select '8 sees only own club' t, string_agg(name, ',') from providers;                                               -- Zpadel Club
select public.register_provider('Again', 'CH');                         -- ERROR: That email already runs a desk.
select public.add_place(:'prov_z', 'Zpadel Bern') as place_z1 \gset
select public.set_place_address(:'place_z1', ' Bahnhofstrasse 1, 3000 Bern ');
select '8 address saved' t, address from places where id = :'place_z1';                                              -- Bahnhofstrasse 1, 3000 Bern
select public.invite_place_desk(:'place_z1', 'not-an-email');           -- ERROR: Enter an email.
select public.invite_place_desk(:'place_z1', 'lena@x.ch');              -- ERROR: That email belongs to a player. One email is one role.
select public.invite_place_desk(:'place_z1', 'deska@x.ch');             -- ERROR: That email already runs a desk elsewhere.
select public.invite_place_desk(:'place_z1', 'owner@z.ch');             -- ERROR: That email is a main admin here.
select public.invite_place_desk(:'place_z1', 'Front@Z.ch');
select '8 desk invited and linked' t, place_id = :'place_z1' as at_place, user_id is not null as linked from venue_admins where email = 'front@z.ch';   -- t | t
select id as front_admin from venue_admins where email = 'front@z.ch' \gset
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000e2';
select '8 front desk sees its place' t, string_agg(name, ',') from places;                                           -- Zpadel Bern
select '8 front desk is not main' t, public.is_main_admin();                                                          -- f
select public.invite_place_desk(:'place_z1', 'x@z.ch');                 -- ERROR: Only the main admin invites desks.
select public.remove_place_desk(:'front_admin');                        -- ERROR: Only the main admin removes desks.
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.invite_place_desk(:'place_z1', 'x@z.ch');                 -- ERROR: Only the main admin invites desks.
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000e1';
select public.remove_place_desk(:'front_admin');
select '8 desk removed' t, count(*) from venue_admins where email = 'front@z.ch';                                    -- 0
reset role; reset request.jwt.claim.sub;
-- ---------------------------------------------------------------- 9. QA fixes (0023)
reset role; reset request.jwt.claim.sub;
-- desk B must not see Lena (Anna's player at A) nor her requests; Mia (now without provider) is visible to A's desk
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select '9 desk B sees no A players' t, count(*) from players where email = 'lena@x.ch';            -- 0
select '9 desk B sees no A requests' t, count(*) from booking_requests r join players p on p.id = r.player_id where p.email = 'lena@x.ch';   -- 0
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select '9 desk A sees lena' t, count(*) from players where email = 'lena@x.ch';                     -- 1
reset role; reset request.jwt.claim.sub;
-- a request at a place: outside the hours refused, inside stored with the place; accept picks a court there
insert into provider_coaches (provider_id, coach_id, status) values (:'prov_b', :'ca', 'active') on conflict (provider_id, coach_id) do update set status = 'active';
update players set provider_id = :'prov_b' where email = 'mia@x.ch';
select id as place_oer from places where name = 'JPadel Oerlikon' \gset
update places set open_time = '09:00', close_time = '21:00' where id = :'place_oer';
insert into work_days (coach_id, day) values (:'ca', current_date + 5) on conflict do nothing;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select public.request_session(:'ca', current_date+5, '07:00', 'private', '{}', '{}', null, 1, null, :'place_oer');   -- ERROR: JPadel Oerlikon is open 09:00 to 21:00.
select public.request_session(:'ca', current_date+5, '20:30', 'private', '{}', '{}', null, 1, null, :'place_oer');   -- ERROR: JPadel Oerlikon is open 09:00 to 21:00.
select public.request_session(:'ca', current_date+5, '10:00', 'private', '{}', '{}', null, 1, null, :'place_a1');    -- ERROR: That place is not at your provider.
select public.request_session(:'ca', current_date+5, '10:00', 'private', '{}', '{}', null, 1, null, :'place_oer') as rq3 \gset
select '9 request carries the place' t, place_id = :'place_oer' as ok, court_id is null as no_court from booking_requests where id = :'rq3';   -- t | t
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.accept_requests(array[:'rq3'::uuid], :'bc1');          -- ERROR: Mia does not train at that place.
select public.accept_requests(array[:'rq3'::uuid], null, :'place_a1');   -- ERROR: Mia does not train at that place.
select '9 accepted at the requested place' t, public.accept_requests(array[:'rq3'::uuid]);   -- 1
select '9 slot at Oerlikon' t, (select place_id from courts where id = s.court_id) = :'place_oer' as ok from slots s where request_id = :'rq3';   -- t
-- deleting the booked session cancels the request
delete from slots where request_id = :'rq3';
select '9 request cancelled with the session' t, status from booking_requests where id = :'rq3';   -- cancelled
reset role; reset request.jwt.claim.sub;
-- renaming a skill follows a paused test
insert into test_drafts (coach_id, player_id, scores, fed, balls) select :'ca', id, '{"Wall play": 3}', '{"Wall play": 7}', 12 from players where email = 'lena@x.ch';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.rename_skill(:'ca', 'Wall play', 'Walls');
reset role; reset request.jwt.claim.sub;
select '9 draft renamed' t, scores::text, fed::text, balls from test_drafts where coach_id = :'ca';   -- {"Walls": 3} | {"Walls": 7} | 12
-- player cards stop at the provider: Mia (B) does not see Lena (A), both Anna's players
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select '9 mia sees no card of lena' t, count(*) from player_cards where id = (select id from players where email = 'lena@x.ch');   -- 0
select '9 mia sees herself' t, count(*) from player_cards where id = (select id from players where email = 'mia@x.ch');           -- 1
reset role; reset request.jwt.claim.sub;
-- a request with nothing named is confirmed at the player's own provider, never elsewhere
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select public.request_session(:'ca', current_date+5, '14:00', 'private', '{}', '{}', null, 1) as rq4 \gset
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select '9 accepted with nothing named' t, public.accept_requests(array[:'rq4'::uuid]);   -- 1
select '9 lands at the players provider' t, (select p.provider_id from courts c join places p on p.id = c.place_id where c.id = s.court_id) = :'prov_b' as ok from slots s where request_id = :'rq4';   -- t
reset role; reset request.jwt.claim.sub;
-- group partners stop at the provider too
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select '9 mia has no mates at A' t, count(*) from public.my_mates() m join players p on p.id = m where p.email = 'lena@x.ch';   -- 0
reset role; reset request.jwt.claim.sub;
-- a court in a tournament cannot be removed; hours cannot cut existing sessions; bands must rise
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.set_place_hours(:'place_a1', '10:00', '12:00');   -- ERROR: ... would fall outside those hours. Move them first.
reset role; reset request.jwt.claim.sub;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
update coaches set bands = '{10,30,20,28,34,40,46}' where id = :'ca';   -- ERROR: Level 3 must start above level 2.
update coaches set wa_template = 'Hi all' where id = :'ca';              -- ERROR: The WhatsApp message needs {slots} where the times go.
reset role; reset request.jwt.claim.sub;
