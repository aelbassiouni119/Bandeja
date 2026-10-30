-- Behaviour test for the desk (venue admin) role. Fresh database: supabase/tests/fresh.sh desk_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000a','a@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d1','desk@x.ch',null);
select public.create_coach('a@x.ch','Anna') as ca \gset
select public.add_venue_admin('Desk@x.ch');
select 'desk unlinked yet' t, user_id is null as ok from venue_admins;                      -- true
update auth.users set email_confirmed_at = now() where email = 'desk@x.ch';
select 'desk linked on confirm' t, user_id is not null as ok from venue_admins;             -- true
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into players (coach_id,name,email) values (:'ca','Lena','lena@x.ch');
insert into slots (coach_id,day,start_time,duration,status) values (:'ca',current_date+3,'18:00',60,'open');
insert into reviews (coach_id,player_id,day,mood,ratings) select :'ca', id, current_date-1,'good','{"Wall play":3}' from players;
select 'coach is not desk' t, public.is_venue_admin() as ok;                                -- false
reset role;
-- desk
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select 'desk is desk' t, public.is_venue_admin() as ok;                                     -- true
select 'desk my_coach_ids' t, count(*) from public.my_coach_ids();                          -- 0 (not a coach)
select 'desk sees coaches' t, count(*) from coaches;                                        -- 1
select 'desk sees players' t, count(*) from players;                                        -- 1
select 'desk sees slots' t, count(*) from slots;                                            -- 1
select 'desk sees reviews' t, count(*) from reviews;                                        -- 0
select 'desk sees own row' t, count(*) from venue_admins;                                   -- 1
update coaches set slot_len = 60 where id = :'ca';
select 'desk cannot edit coach' t, slot_len = 90 as ok from coaches where id = :'ca';       -- true
update players set level = 7 where coach_id = :'ca';
select 'desk cannot edit player' t, level = 2 as ok from players where coach_id = :'ca';    -- true
select public.add_coach_to_provider((select id from providers limit 1), 'bruno@x.ch','Bruno') as cb \gset
select 'desk added bruno' t, status from provider_coaches where coach_id = :'cb';   -- active
select 'desk sees both coaches' t, count(*) from coaches;                                   -- 2
insert into venue_admins (email) values ('x@x.ch');                                         -- ERROR (rls)
select 'desk cannot add admins' t, count(*) from venue_admins;                              -- 1
reset role;
-- a player sees nothing of the desk table
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select 'lena is desk' t, public.is_venue_admin() as ok;                                     -- false
select 'lena sees admins' t, count(*) from venue_admins;                                    -- 0
reset role;
