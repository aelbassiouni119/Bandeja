-- 0025: desk customers and handing them to a coach. Fresh database: supabase/tests/fresh.sh customers_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000a','anna@x.ch',now()),
 ('00000000-0000-0000-0000-00000000000b','bruno@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d1','deska@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d2','deskb@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now());
select public.add_venue_admin('deska@x.ch');
select public.add_venue_admin('deskb@x.ch', 'JPadel');
select id as prov_a from providers where name = 'Bandeja' \gset
select id as prov_b from providers where name = 'JPadel' \gset
select public.create_coach('anna@x.ch','Anna') as ca \gset
select public.create_coach('bruno@x.ch','Bruno') as cb \gset
update provider_coaches set provider_id = :'prov_b' where coach_id = :'cb';
-- ---------------------------------------------------------------- 1. the desk adds a customer
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.add_customer('Lena', 'Lena@x.ch', '079') as cu1 \gset
select '1 stored lowercase under provider A' t, email = 'lena@x.ch' and provider_id = :'prov_a' as ok from provider_players where id = :'cu1';
select '1 duplicate refused' t, public.add_customer('Lena again', 'lena@x.ch');   -- error
select '1 coach email refused' t, public.add_customer('Anna', 'anna@x.ch');       -- error
select '1 bad email refused' t, public.add_customer('Nobody', 'nope');            -- error
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select '1 coach cannot add customers' t, public.add_customer('X', 'x@x.ch');      -- error
select '1 coach sees no customer list' t, count(*) from provider_players;         -- 0
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select '1 other desk sees nothing' t, count(*) from provider_players;             -- 0
select '1 other desk cannot assign' t, public.assign_customer_coach(:'cu1', :'cb');   -- error
reset role;
-- ---------------------------------------------------------------- 2. handing over to a coach
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select '2 coach of another club refused' t, public.assign_customer_coach(:'cu1', :'cb');   -- error
select public.assign_customer_coach(:'cu1', :'ca') as pl1 \gset
select '2 player row under Anna, linked to Lena''s account' t, coach_id = :'ca' and user_id = '00000000-0000-0000-0000-0000000000a1' and added_by_desk and provider_id = :'prov_a' as ok from players where id = :'pl1';
select '2 customer marked' t, coach_id = :'ca' and player_id = :'pl1' as ok from provider_players where id = :'cu1';
select '2 second hand-over refused' t, public.assign_customer_coach(:'cu1', :'ca');   -- error
reset role;
select '2 level history written' t, count(*) = 1 as ok from level_history where player_id = :'pl1';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select '2 anna sees lena' t, count(*) = 1 as ok from players where id = :'pl1';
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select '2 lena sees herself and her coach' t, (select count(*) from players where user_id = auth.uid()) = 1 and (select count(*) from coaches where id = :'ca') = 1 as ok;
reset role;
