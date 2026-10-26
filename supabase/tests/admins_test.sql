-- Behaviour test for coach admins. Run after stubs + 0001 + 0002 (fresh database).
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000c','coach@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000e5','admin@x.ch',null);
select public.create_coach('coach@x.ch','Hassan') as coach_id \gset
select public.add_coach_admin('coach@x.ch','Admin@x.ch');
select 'admin row unlinked' t, user_id is null as ok from coach_admins;              -- true (not confirmed yet)
update auth.users set email_confirmed_at = now() where email = 'admin@x.ch';
select 'admin row linked' t, user_id is not null as ok from coach_admins;            -- true

-- coach adds Lena and the admin as players
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into players (coach_id,name,email,level) values (:'coach_id','Lena H','lena@x.ch',3.2),(:'coach_id','Amin E','admin@x.ch',2.0);
select 'coach sees admins' t, count(*) from coach_admins;                            -- 1
reset role;

-- admin acts as coach
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000e5';
select 'admin my_coach_ids' t, count(*) from public.my_coach_ids();                  -- 1
select 'admin sees coach row' t, count(*) from coaches;                              -- 1
select 'admin sees all players' t, count(*) from players;                            -- 2
select 'admin sees own admin row' t, count(*) from coach_admins;                     -- 1
update coaches set slot_len = 60 where id = :'coach_id';                             -- ok
select 'admin updated coach' t, slot_len = 60 as ok from coaches;                    -- true
update players set level = 5 where email = 'lena@x.ch';                              -- ok (acts as coach)
select 'admin set level' t, level = 5 as ok from players where email = 'lena@x.ch';  -- true
insert into players (coach_id,name,email) values (:'coach_id','Nora F','nora@x.ch');  -- ok
select 'admin can write coach avatar' t, public.can_write_avatar(:'coach_id' || '/coach/a.jpg') as ok;  -- true
-- admin as player: own player row
select 'admin own player row' t, count(*) from players where user_id = auth.uid();   -- 1
reset role;

-- Lena (player) is unaffected and cannot see the admins table or edit the coach
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select 'lena sees admins' t, count(*) from coach_admins;                             -- 0
select 'lena sees coach' t, count(*) from coaches;                                   -- 1 (read-only, as player)
update coaches set slot_len = 90 where id = :'coach_id';
select 'lena cannot edit coach' t, slot_len = 60 as ok from coaches;                 -- true
select 'lena sees players' t, count(*) from players;                                 -- 1
insert into coach_admins (coach_id, email) values (:'coach_id','lena@x.ch');          -- error: RLS
select 'lena not admin' t, count(*) from public.my_coach_ids();                      -- 0
reset role;
