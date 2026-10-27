-- Behaviour test for own names and photo ownership. Run on a fresh database: supabase/tests/fresh.sh names_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000c','coach@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a2','marco@x.ch',now());
select public.create_coach('coach@x.ch','Hassan') as coach_id \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into players (coach_id,name,email) values (:'coach_id','Lena 2','lena@x.ch'),(:'coach_id','Marco B','marco@x.ch') ;
select id as lena from players where email = 'lena@x.ch' \gset
-- coach cannot set a player's own name or photo, but still edits the label and level
update players set own_name = 'X' where id = :'lena';                 -- ERROR: Players choose their own name and photo.
update players set photo_path = 'x.jpg' where id = :'lena';           -- ERROR: Players choose their own name and photo.
update players set name = 'Lena (Tue)', level = 4 where id = :'lena';  -- ok
select 'coach label' t, name = 'Lena (Tue)' as ok from players where id = :'lena';                  -- true
select 'coach writes own photo' t, public.can_write_avatar(:'coach_id' || '/coach/a.jpg') as ok;    -- true
select 'coach writes player photo' t, public.can_write_avatar(:'coach_id' || '/' || :'lena' || '/a.jpg') as ok;  -- false
reset role;
-- Lena picks her name and photo, cannot touch the label
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
update players set own_name = 'Lena Hartmann', photo_path = 'p.jpg' where id = :'lena';  -- ok
update players set name = 'Boss' where id = :'lena';                                      -- ERROR: Only your coach can change that
select 'lena own name' t, own_name = 'Lena Hartmann' and name = 'Lena (Tue)' as ok from players where id = :'lena';  -- true
select 'lena writes own photo' t, public.can_write_avatar(:'coach_id' || '/' || :'lena' || '/a.jpg') as ok;   -- true
select 'lena sees own card name' t, name from player_cards where id = :'lena';          -- Lena Hartmann
reset role;
-- Marco sees Lena by her chosen name; Lena sees Marco by the label (no own name yet)
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select 'marco sees lena as' t, name from player_cards where id = :'lena';               -- Lena Hartmann
reset role;
select 'first_name uses own' t, public.first_name(:'lena');                             -- Lena
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select 'lena sees marco as' t, name from player_cards where id <> :'lena';            -- Marco B
reset role;
