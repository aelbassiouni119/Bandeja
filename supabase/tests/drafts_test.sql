-- test_drafts (0015): the coach keeps an unfinished level test; the player cannot see it.
-- Fresh database: supabase/tests/fresh.sh drafts_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000a','a@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now());
select public.create_coach('a@x.ch','Anna') as ca \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into players (coach_id,name,email) values (:'ca','Lena','lena@x.ch');
select id as lena from players \gset
insert into test_drafts (coach_id,player_id,scores) values (:'ca',:'lena','{"Wall play":3}');
update test_drafts set scores = '{"Wall play":3,"Volleys":4}' where player_id = :'lena';
select 'coach reads draft' t, scores->>'Volleys' from test_drafts;            -- 4
reset role;
update players set user_id = '00000000-0000-0000-0000-0000000000a1' where id = :'lena';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select 'player sees no draft' t, count(*) from test_drafts;                 -- 0
insert into test_drafts (coach_id,player_id) values (:'ca',:'lena');        -- ERROR: new row violates row-level security policy
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
delete from test_drafts where player_id = :'lena';
select 'draft gone after save' t, count(*) from test_drafts;                 -- 0
reset role;
-- ---------------------------------------------------------------- quality counts (0021)
select 'q columns exist' t, count(*) from information_schema.columns where table_name in ('assessments','test_drafts') and column_name in ('fed_quality','pressure_quality');   -- 4
