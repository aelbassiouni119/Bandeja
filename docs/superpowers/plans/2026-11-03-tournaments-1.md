# Tournaments part 1 — profiles, ratings, creation, registration, schedule

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Competitor profiles with a seeded rating and a short ID; providers get a country; the desk creates and publishes tournaments with divisions; players and coaches register as pairs; "Generate matches" builds the round robin, schedules it on courts and blocks them.

**Architecture:** One migration `0017_tournaments.sql` (four parts, one per DB task): region + competitors; tournament tables and read policies; registration functions; generation. The app gets a separate loader for tournament data (`src/lib/tournaments.ts`, not part of the main `Data` object), a shared page for players and coaches (`src/shared/Tournaments.tsx`) and a desk page (`src/desk/Tournaments.tsx`). Scores, closing, points update and rankings are plan 2.

**Tech Stack:** Postgres/Supabase (RLS, SECURITY DEFINER, plpgsql), React 18 + TS, tests via `supabase/tests/fresh.sh <file>.sql` on docker `bandeja_pg`.

**Spec:** `docs/superpowers/specs/2026-11-03-tournaments-design.md`

## Global Constraints

- New table → RLS on, policies, `grant … to authenticated`. Never anything to `anon`. Trigger functions: `revoke execute … from public, anon, authenticated`.
- Everything a player or desk must not bypass lives in SECURITY DEFINER functions with explicit caller checks.
- `\gset` lines carry no trailing comment. Tests run with `\set ON_ERROR_STOP 0`.
- `npm run build` green before each commit touching `src/`. Branch `tournaments`. Never touch production.
- Rating seed: `1000 + (level − 3) × 150`, no cap. Coaches and players without a level: 1000. Seed only at profile creation.
- Tag: `^[A-Z]{3}-[0-9]{3}$`, first three letters of the first name upper-cased, padded with `X`, random digits, unique.
- Partner hold: 48 h; an unanswered or declined invite drops the whole entry and tells the registering player.
- Gating: each player ≥ floor; pair average ≤ ceiling.
- Notifications exist only for players (table is per player + coach); coaches see tournament state on the tab only.

## Review Focus

1. A place-tied admin must not create or see tournaments at the provider's other place. (Task 2 test)
2. A player from another country must not see the tournament; a desk of another provider must not either. (Task 2 test)
3. Registration must refuse: below floor, pair average above ceiling, full division, same person twice, a person already in another division of the tournament, after the deadline, with yourself as partner. (Task 3 test)
4. Generate must never put two matches of one pair in the same time slot, must skip courts already taken by a session or rental, and must refuse when matches outnumber slots instead of producing a partial schedule. (Task 4 test)
5. Once blocks exist, a rental or session on that court and time must be refused by `court_busy`. (Task 4 test)

---

### Task 1: Migration part A — region on providers, competitor profiles

**Files:** create `supabase/migrations/0017_tournaments.sql`, `supabase/tests/tournaments_test.sql`.

**Produces:** `providers.country` (default 'CH'), `providers.city`; table `competitors`; view `competitor_cards`; functions `my_competitor_id()`, `my_countries()`, `ensure_competitor()`, `find_competitor(text)`, `set_my_region(country, city)`, `set_provider_region(provider, country, city)`.

- [ ] Branch `git checkout -b tournaments`. Write the test header and section 1:

```sql
-- Tournaments (0017). Fresh database: supabase/tests/fresh.sh tournaments_test.sql
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000a','anna@x.ch',now()),      -- coach, provider A (CH)
 ('00000000-0000-0000-0000-00000000000b','bruno@x.ch',now()),     -- coach, provider B (DE)
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),      -- Anna's player, level 4
 ('00000000-0000-0000-0000-0000000000a2','marco@x.ch',now()),     -- Anna's player, level 2
 ('00000000-0000-0000-0000-0000000000a3','nora@x.ch',now()),      -- Anna's player, level 5
 ('00000000-0000-0000-0000-0000000000a4','omar@x.ch',now()),      -- Anna's player, level 3
 ('00000000-0000-0000-0000-0000000000b1','paul@x.ch',now()),      -- Bruno's player (DE)
 ('00000000-0000-0000-0000-0000000000d1','deska@x.ch',now()),     -- desk A, whole provider
 ('00000000-0000-0000-0000-0000000000d2','deskb@x.ch',now()),     -- desk B
 ('00000000-0000-0000-0000-0000000000d3','placea2@x.ch',now());   -- desk A, tied to place A2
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
select '1 marco finds lena by tag' t, name from public.find_competitor((select tag from competitors where id = :'lena'));   -- Lena H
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
```

- [ ] Run → expect `relation "competitors" does not exist`. Then write part A:

```sql
-- 0017: tournaments, part 1. Competitor profiles with a rating in points and a short ID, a country per provider,
-- tournaments with divisions by points, pair registration, and a generated round-robin schedule that blocks courts.
-- Scores, closing and rankings follow in 0018.

-- ---------------------------------------------------------------- A. where in the world, and who competes
alter table public.providers add column country text not null default 'CH' check (country ~ '^[A-Z]{2}$');
alter table public.providers add column city text;
create or replace function public.set_provider_region(p_provider uuid, p_country text, p_city text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_provider_admin(p_provider) then raise exception 'Only the desk can change that.'; end if;
  update providers set country = upper(trim(p_country)), city = nullif(trim(coalesce(p_city, '')), '') where id = p_provider;
end $$;

create table public.competitors (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null unique references auth.users(id) on delete cascade,
  tag            text not null unique check (tag ~ '^[A-Z]{3}-[0-9]{3}$'),
  name           text not null,
  country        text not null default 'CH' check (country ~ '^[A-Z]{2}$'),
  city           text,
  rating         numeric(7,2) not null default 1000,
  matches_played int not null default 0,
  created_at     timestamptz not null default now()
);
alter table public.competitors enable row level security;
create policy competitors_self on public.competitors for select to authenticated using (user_id = auth.uid());
grant select on public.competitors to authenticated;
-- what everyone may see of everyone: enough for partner lookup, opponents and rankings
create view public.competitor_cards with (security_invoker = false) as
  select id, tag, name, country, city, round(rating)::int as rating, matches_played from public.competitors;
revoke all on public.competitor_cards from anon;
grant select on public.competitor_cards to authenticated;

create or replace function public.my_competitor_id() returns uuid
language sql stable security definer set search_path = public as $$
  select id from competitors where user_id = auth.uid()
$$;
-- countries I belong to: my profile's, my providers' (desk), my coach's providers' (player), my own providers' (coach)
create or replace function public.my_countries() returns setof text
language sql stable security definer set search_path = public as $$
  select country from competitors where user_id = auth.uid()
  union select p.country from providers p where p.id in (select public.my_provider_ids())
  union select p.country from providers p join provider_coaches pc on pc.provider_id = p.id
        where pc.status = 'active' and (pc.coach_id in (select public.my_coach_ids()) or pc.coach_id in (select public.my_coaches_as_player()))
$$;

-- My profile, created on first use from my player row (rating from the level test) or my coach row (1000).
create or replace function public.ensure_competitor() returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid; nm text; lvl numeric; ctry text; t text; base text; n int := 0;
begin
  select id into cid from competitors where user_id = auth.uid();
  if cid is not null then return cid; end if;
  select coalesce(p.own_name, p.name), p.level, pr.country into nm, lvl, ctry
    from players p join coaches c on c.id = p.coach_id
    left join provider_coaches pc on pc.coach_id = c.id and pc.status = 'active'
    left join providers pr on pr.id = pc.provider_id
    where p.user_id = auth.uid() order by p.created_at, pc.created_at limit 1;
  if nm is null then
    select c.name, pr.country into nm, ctry from coaches c
      left join provider_coaches pc on pc.coach_id = c.id and pc.status = 'active'
      left join providers pr on pr.id = pc.provider_id
      where c.user_id = auth.uid() order by c.created_at, pc.created_at limit 1;
  end if;
  if nm is null then raise exception 'Create a player or coach account first.'; end if;
  base := upper(regexp_replace(split_part(trim(nm), ' ', 1), '[^A-Za-z]', '', 'g'));
  base := rpad(substr(base, 1, 3), 3, 'X');
  loop
    t := base || '-' || lpad((floor(random() * 1000))::int::text, 3, '0');
    exit when not exists (select 1 from competitors where tag = t);
    n := n + 1; if n > 2000 then raise exception 'Could not make an ID. Try again.'; end if;
  end loop;
  insert into competitors (user_id, tag, name, country, rating)
    values (auth.uid(), t, nm, coalesce(ctry, 'CH'), case when lvl is null then 1000 else 1000 + (lvl - 3) * 150 end)
    returning id into cid;
  return cid;
end $$;
create or replace function public.find_competitor(p_tag text) returns setof public.competitor_cards
language sql stable security definer set search_path = public as $$
  select * from competitor_cards where tag = upper(trim(p_tag))
$$;
create or replace function public.set_my_region(p_country text, p_city text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update competitors set country = upper(trim(p_country)), city = nullif(trim(coalesce(p_city, '')), '') where user_id = auth.uid();
  if not found then raise exception 'No profile yet.'; end if;
end $$;
revoke execute on function public.set_provider_region(uuid, text, text), public.my_competitor_id(), public.my_countries(), public.ensure_competitor(),
  public.find_competitor(text), public.set_my_region(text, text) from public, anon;
grant execute on function public.set_provider_region(uuid, text, text), public.my_competitor_id(), public.my_countries(), public.ensure_competitor(),
  public.find_competitor(text), public.set_my_region(text, text) to authenticated;
```

- [ ] Run; expected section 1 lines as commented. Note `rating` prints as `1150.00`. Commit `0017 A: provider region, competitor profiles with seeded rating and ID`.

---

### Task 2: Migration part B — tournament tables, desk creation, visibility

**Produces:** tables `tournaments`, `divisions`, `entries`, `matches`, `tournament_blocks`; functions `create_tournament(...)`, `update_tournament(...)`, `publish_tournament`, `close_registration`, `delete_tournament`; policies.

- [ ] Append test section 2:

```sql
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
select '2 place A2 admin sees nothing at A1' t, count(*) from tournaments;  -- 0
select public.create_tournament(:'prov_a', :'place_a1', 'Nope', array[current_date+20], '09:00', '13:00', array[:'ca1'::uuid], 60, 3, 6, true, now() + interval '7 days', '[{"name":"D","min":0,"max":9999,"pairs":4}]');   -- ERROR: Not your place.
select public.create_tournament(:'prov_a', :'place_a2', 'A2 Cup', array[current_date+30], '09:00', '12:00', array[:'a21'::uuid], 60, 1, 6, false, now() + interval '7 days', '[{"name":"D","min":0,"max":9999,"pairs":3}]') as t2 \gset
select '2 place admin creates at own place' t, count(*) from tournaments;   -- 1
select public.delete_tournament(:'t2');
select '2 draft deleted' t, count(*) from tournaments;                      -- 0
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.update_tournament(:'t1', 'Autumn Open', array[current_date+14, current_date+15], '09:00', '13:00', array[:'ca1'::uuid, :'ca2'::uuid], 60, 3, 6, true, now() + interval '7 days', null);   -- ERROR: Only a draft can be edited.
reset role;
```

- [ ] Run → `function public.create_tournament … does not exist`. Append part B:

```sql
-- ---------------------------------------------------------------- B. tournaments
create table public.tournaments (
  id                 uuid primary key default gen_random_uuid(),
  provider_id        uuid not null references public.providers(id) on delete cascade,
  place_id           uuid not null references public.places(id) on delete cascade,
  name               text not null check (length(trim(name)) >= 2),
  days               date[] not null check (cardinality(days) >= 1),
  day_start          time not null,
  day_end            time not null check (day_end > day_start),
  court_ids          uuid[] not null check (cardinality(court_ids) >= 1),
  match_minutes      int not null default 60 check (match_minutes between 20 and 240),
  sets_best_of       int not null default 3 check (sets_best_of in (1, 3)),
  games_per_set      int not null default 6 check (games_per_set between 4 and 9),
  tiebreak           boolean not null default true,
  registration_until timestamptz not null,
  status             text not null default 'draft' check (status in ('draft','open','closed','generated','finished')),
  created_by         uuid references auth.users(id) on delete set null,
  created_at         timestamptz not null default now()
);
create table public.divisions (
  id            uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  name          text not null check (length(trim(name)) >= 1),
  position      int not null default 0,
  min_rating    int not null default 0,
  max_rating    int not null default 9999 check (max_rating >= min_rating),
  max_pairs     int not null default 4 check (max_pairs between 2 and 64)
);
create table public.entries (
  id          uuid primary key default gen_random_uuid(),
  division_id uuid not null references public.divisions(id) on delete cascade,
  p1          uuid not null references public.competitors(id) on delete cascade,
  p2          uuid not null references public.competitors(id) on delete cascade,
  status      text not null default 'pending' check (status in ('pending','accepted','declined','expired','withdrawn','dropped')),
  hold_until  timestamptz not null default now() + interval '48 hours',
  created_at  timestamptz not null default now(),
  answered_at timestamptz,
  check (p1 <> p2)
);
create index on public.entries (division_id, status);
create table public.matches (
  id            uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  division_id   uuid not null references public.divisions(id) on delete cascade,
  round         int not null,
  entry_a       uuid not null references public.entries(id) on delete cascade,
  entry_b       uuid not null references public.entries(id) on delete cascade,
  court_id      uuid not null references public.courts(id) on delete restrict,
  day           date not null,
  start_time    time not null,
  duration      int not null,
  status        text not null default 'scheduled' check (status in ('scheduled','reported','confirmed','walkover','void')),
  score         jsonb,
  winner        uuid references public.entries(id) on delete set null,
  reported_by   uuid references public.competitors(id) on delete set null,
  confirmed_by  uuid references public.competitors(id) on delete set null,
  note          text,
  created_at    timestamptz not null default now()
);
create table public.tournament_blocks (
  id            uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  match_id      uuid references public.matches(id) on delete cascade,
  court_id      uuid not null references public.courts(id) on delete cascade,
  day           date not null,
  start_time    time not null,
  duration      int not null
);
alter table public.tournaments enable row level security;
alter table public.divisions enable row level security;
alter table public.entries enable row level security;
alter table public.matches enable row level security;
alter table public.tournament_blocks enable row level security;

-- the desk of the place sees everything there; everyone in the provider's country sees published tournaments
create or replace function public.visible_tournament_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select t.id from tournaments t where t.place_id in (select public.my_place_ids())
  union
  select t.id from tournaments t join providers p on p.id = t.provider_id
   where t.status <> 'draft' and p.country in (select public.my_countries())
$$;
create policy tournaments_read on public.tournaments for select to authenticated using (id in (select public.visible_tournament_ids()));
create policy divisions_read   on public.divisions   for select to authenticated using (tournament_id in (select public.visible_tournament_ids()));
create policy entries_read     on public.entries     for select to authenticated using (
  p1 = public.my_competitor_id() or p2 = public.my_competitor_id()
  or division_id in (select d.id from divisions d where d.tournament_id in (select t.id from tournaments t where t.place_id in (select public.my_place_ids())))
  or (status = 'accepted' and division_id in (select d.id from divisions d where d.tournament_id in (select public.visible_tournament_ids()))));
create policy matches_read     on public.matches     for select to authenticated using (tournament_id in (select public.visible_tournament_ids()));
create policy blocks_read      on public.tournament_blocks for select to authenticated using (tournament_id in (select public.visible_tournament_ids()));
grant select on public.tournaments, public.divisions, public.entries, public.matches, public.tournament_blocks to authenticated;

-- divisions come as [{"name","min","max","pairs"}]
create or replace function public.set_divisions(p_tournament uuid, p_divisions jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare d jsonb; i int := 0;
begin
  if p_divisions is null or jsonb_typeof(p_divisions) <> 'array' or jsonb_array_length(p_divisions) = 0 then raise exception 'Add at least one division.'; end if;
  delete from divisions where tournament_id = p_tournament;
  for d in select * from jsonb_array_elements(p_divisions) loop
    i := i + 1;
    insert into divisions (tournament_id, name, position, min_rating, max_rating, max_pairs)
      values (p_tournament, coalesce(d->>'name', 'Division ' || i), i, coalesce((d->>'min')::int, 0), coalesce((d->>'max')::int, 9999), coalesce((d->>'pairs')::int, 4));
  end loop;
end $$;
revoke execute on function public.set_divisions(uuid, jsonb) from public, anon, authenticated;

create or replace function public.check_tournament_shape(p_provider uuid, p_place uuid, p_days date[], p_start time, p_end time, p_courts uuid[], p_until timestamptz) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_place not in (select public.my_place_ids()) or not exists (select 1 from places where id = p_place and provider_id = p_provider) then raise exception 'Not your place.'; end if;
  if p_days is null or cardinality(p_days) = 0 then raise exception 'Pick at least one day.'; end if;
  if p_start is null or p_end is null or p_end <= p_start then raise exception 'The day must end after it starts.'; end if;
  if p_courts is null or cardinality(p_courts) = 0 then raise exception 'Pick at least one court.'; end if;
  if exists (select 1 from unnest(p_courts) c where c not in (select id from courts where place_id = p_place)) then raise exception 'Every court must be at that place.'; end if;
  if p_until is null then raise exception 'Set a registration deadline.'; end if;
end $$;
revoke execute on function public.check_tournament_shape(uuid, uuid, date[], time, time, uuid[], timestamptz) from public, anon, authenticated;

create or replace function public.create_tournament(p_provider uuid, p_place uuid, p_name text, p_days date[], p_start time, p_end time, p_courts uuid[],
  p_minutes int, p_best_of int, p_games int, p_tiebreak boolean, p_until timestamptz, p_divisions jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare tid uuid;
begin
  perform public.check_tournament_shape(p_provider, p_place, p_days, p_start, p_end, p_courts, p_until);
  insert into tournaments (provider_id, place_id, name, days, day_start, day_end, court_ids, match_minutes, sets_best_of, games_per_set, tiebreak, registration_until, created_by)
    values (p_provider, p_place, trim(p_name), (select array_agg(distinct d order by d) from unnest(p_days) d), p_start, p_end, p_courts, coalesce(p_minutes, 60), coalesce(p_best_of, 3), coalesce(p_games, 6), coalesce(p_tiebreak, true), p_until, auth.uid())
    returning id into tid;
  perform public.set_divisions(tid, p_divisions);
  return tid;
end $$;
create or replace function public.update_tournament(p_id uuid, p_name text, p_days date[], p_start time, p_end time, p_courts uuid[],
  p_minutes int, p_best_of int, p_games int, p_tiebreak boolean, p_until timestamptz, p_divisions jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare t tournaments;
begin
  select * into t from tournaments where id = p_id and place_id in (select public.my_place_ids());
  if t.id is null then raise exception 'Not your tournament.'; end if;
  if t.status <> 'draft' then raise exception 'Only a draft can be edited.'; end if;
  perform public.check_tournament_shape(t.provider_id, t.place_id, p_days, p_start, p_end, p_courts, p_until);
  update tournaments set name = trim(p_name), days = (select array_agg(distinct d order by d) from unnest(p_days) d), day_start = p_start, day_end = p_end, court_ids = p_courts,
    match_minutes = coalesce(p_minutes, 60), sets_best_of = coalesce(p_best_of, 3), games_per_set = coalesce(p_games, 6), tiebreak = coalesce(p_tiebreak, true), registration_until = p_until
    where id = p_id;
  if p_divisions is not null then perform public.set_divisions(p_id, p_divisions); end if;
end $$;
create or replace function public.publish_tournament(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t tournaments;
begin
  select * into t from tournaments where id = p_id and place_id in (select public.my_place_ids());
  if t.id is null then raise exception 'Not your tournament.'; end if;
  if t.status <> 'draft' then raise exception 'Already published.'; end if;
  if t.registration_until <= now() then raise exception 'The registration deadline is already past.'; end if;
  if t.days[1] < current_date then raise exception 'The first day is already past.'; end if;
  if not exists (select 1 from divisions where tournament_id = p_id) then raise exception 'Add at least one division.'; end if;
  update tournaments set status = 'open' where id = p_id;
end $$;
create or replace function public.close_registration(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update tournaments set status = 'closed' where id = p_id and status = 'open' and place_id in (select public.my_place_ids());
  if not found then raise exception 'Not your tournament, or registration is not open.'; end if;
end $$;
create or replace function public.delete_tournament(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from tournaments where id = p_id and status = 'draft' and place_id in (select public.my_place_ids());
  if not found then raise exception 'Only a draft can be deleted.'; end if;
end $$;
revoke execute on function public.visible_tournament_ids(), public.create_tournament(uuid, uuid, text, date[], time, time, uuid[], int, int, int, boolean, timestamptz, jsonb),
  public.update_tournament(uuid, text, date[], time, time, uuid[], int, int, int, boolean, timestamptz, jsonb), public.publish_tournament(uuid), public.close_registration(uuid), public.delete_tournament(uuid) from public, anon;
grant execute on function public.visible_tournament_ids(), public.create_tournament(uuid, uuid, text, date[], time, time, uuid[], int, int, int, boolean, timestamptz, jsonb),
  public.update_tournament(uuid, text, date[], time, time, uuid[], int, int, int, boolean, timestamptz, jsonb), public.publish_tournament(uuid), public.close_registration(uuid), public.delete_tournament(uuid) to authenticated;
```

- [ ] Run; check section 2 against the comments. Commit `0017 B: tournament tables, desk creation, visibility by place and country`.

---

### Task 3: Migration part C — registration as a pair

**Produces:** `register_pair(division, partner_tag)`, `answer_entry(entry, accept)`, `withdraw_entry(entry)`, `expire_entries(tournament)`, `notify_competitor(...)`; notification kinds `tourney_invite`, `tourney_answer`, `tourney_dropped`, `tourney_matches`; `ref_kind` gains `tournament`, `entry`, `match`.

- [ ] Append test section 3:

```sql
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
select public.register_pair(:'div2', :'tag_marco');                -- ERROR: Your rating is above 1100. Pick a higher division.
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
-- Rita registers again with Sven; Sven accepts; a full division refuses the next pair
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a5';
select public.register_pair(:'div2', :'tag_sven') as e4 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a6';
select public.answer_entry(:'e4', true);
reset role;
select '3 division 2 has 2 pairs' t, count(*) from entries where division_id = :'div2' and status = 'accepted';   -- 2
-- withdraw and re-register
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
```

- [ ] Run → `function public.register_pair … does not exist`. Append part C:

```sql
-- ---------------------------------------------------------------- C. registering as a pair
alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('confirmed','filled','invite','invite_answer','cancelled','group_joined','group_confirmed','declined','moved',
                  'tourney_invite','tourney_answer','tourney_dropped','tourney_matches','tourney_score','tourney_result'));
alter table public.notifications drop constraint notifications_ref_kind_check;
alter table public.notifications add constraint notifications_ref_kind_check check (ref_kind in ('request','slot','tournament','entry','match'));

-- a notice to a competitor: lands in their player inbox (any of their player rows); coaches have none and see it on the tab
create or replace function public.notify_competitor(p_to uuid, p_kind text, p_text text, p_ref_kind text, p_ref uuid) returns void
language plpgsql security definer set search_path = public as $$
declare pl players;
begin
  select p.* into pl from players p join competitors c on c.user_id = p.user_id where c.id = p_to order by p.created_at limit 1;
  if pl.id is not null then
    insert into notifications (coach_id, player_id, kind, text, ref_kind, ref_id) values (pl.coach_id, pl.id, p_kind, p_text, p_ref_kind, p_ref);
  end if;
end $$;
revoke execute on function public.notify_competitor(uuid, text, text, text, uuid) from public, anon, authenticated;

-- invitations past their hold: the pair is dropped and the one who registered is told
create or replace function public.expire_entries(p_tournament uuid) returns void
language plpgsql security definer set search_path = public as $$
declare e record;
begin
  for e in select en.*, t.name as tname from entries en join divisions d on d.id = en.division_id join tournaments t on t.id = d.tournament_id
           where t.id = p_tournament and en.status = 'pending' and en.hold_until < now() loop
    update entries set status = 'expired', answered_at = now() where id = e.id;
    perform public.notify_competitor(e.p1, 'tourney_dropped', (select name from competitors where id = e.p2) || ' did not answer in time. Register again with someone else for ' || e.tname || '.', 'tournament', p_tournament);
  end loop;
end $$;

create or replace function public.register_pair(p_division uuid, p_partner_tag text) returns uuid
language plpgsql security definer set search_path = public as $$
declare me uuid; partner competitors; d divisions; t tournaments; mine competitors; eid uuid; taken int;
begin
  me := public.ensure_competitor();
  select * into mine from competitors where id = me;
  select * into d from divisions where id = p_division;
  if d.id is null then raise exception 'That division no longer exists.'; end if;
  select * into t from tournaments where id = d.tournament_id;
  if t.status <> 'open' or t.registration_until <= now() or not exists (select 1 from providers p where p.id = t.provider_id and p.country in (select public.my_countries())) then
    raise exception 'Registration is closed.';
  end if;
  perform public.expire_entries(t.id);
  select * into partner from competitors where tag = upper(trim(coalesce(p_partner_tag, '')));
  if partner.id is null then raise exception 'No player with that ID.'; end if;
  if partner.id = me then raise exception 'Pick someone else as your partner.'; end if;
  if exists (select 1 from entries e join divisions x on x.id = e.division_id where x.tournament_id = t.id and e.status in ('pending','accepted') and (e.p1 = me or e.p2 = me)) then
    raise exception 'You are already in this tournament.';
  end if;
  if exists (select 1 from entries e join divisions x on x.id = e.division_id where x.tournament_id = t.id and e.status in ('pending','accepted') and (e.p1 = partner.id or e.p2 = partner.id)) then
    raise exception '% is already in this tournament.', partner.name;
  end if;
  if mine.rating < d.min_rating then raise exception 'You need % points for %.', d.min_rating, d.name; end if;
  if partner.rating < d.min_rating then raise exception '% needs % points for %.', partner.name, d.min_rating, d.name; end if;
  if (mine.rating + partner.rating) / 2 > d.max_rating then raise exception 'Your rating is above %. Pick a higher division.', d.max_rating; end if;
  select count(*) into taken from entries where division_id = d.id and status in ('pending','accepted');
  if taken >= d.max_pairs then raise exception '% is full.', d.name; end if;
  insert into entries (division_id, p1, p2) values (d.id, me, partner.id) returning id into eid;
  perform public.notify_competitor(partner.id, 'tourney_invite', mine.name || ' wants to play ' || t.name || ' (' || d.name || ') with you. Answer within 48 hours.', 'entry', eid);
  return eid;
end $$;

create or replace function public.answer_entry(p_entry uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = public as $$
declare e entries; me uuid; t tournaments; d divisions;
begin
  me := public.ensure_competitor();
  select * into e from entries where id = p_entry;
  if e.id is null or e.p2 <> me then raise exception 'Only the invited partner can answer.'; end if;
  if e.status = 'expired' or (e.status = 'pending' and e.hold_until < now()) then
    update entries set status = 'expired', answered_at = now() where id = e.id and status = 'pending';
    raise exception 'That invitation has expired.';
  end if;
  if e.status <> 'pending' then raise exception 'That invitation was already answered.'; end if;
  select * into d from divisions where id = e.division_id; select * into t from tournaments where id = d.tournament_id;
  if t.status <> 'open' then raise exception 'Registration is closed.'; end if;
  update entries set status = case when p_accept then 'accepted' else 'declined' end, answered_at = now() where id = e.id;
  perform public.notify_competitor(e.p1, 'tourney_answer', (select name from competitors where id = me) || case when p_accept then ' is in: you play ' || t.name || ' (' || d.name || ') together.' else ' said no to ' || t.name || '. Register again with someone else.' end, 'entry', e.id);
end $$;

create or replace function public.withdraw_entry(p_entry uuid) returns void
language plpgsql security definer set search_path = public as $$
declare e entries; me uuid; t tournaments; other uuid;
begin
  me := public.ensure_competitor();
  select * into e from entries where id = p_entry;
  if e.id is null or (e.p1 <> me and e.p2 <> me) then raise exception 'Not your entry.'; end if;
  if e.status not in ('pending','accepted') then raise exception 'That entry is no longer active.'; end if;
  select t.* into t from tournaments t join divisions d on d.tournament_id = t.id where d.id = e.division_id;
  if t.status not in ('open','closed') then raise exception 'The matches are already set. Ask the desk.'; end if;
  update entries set status = 'withdrawn', answered_at = now() where id = e.id;
  other := case when e.p1 = me then e.p2 else e.p1 end;
  perform public.notify_competitor(other, 'tourney_dropped', (select name from competitors where id = me) || ' withdrew your pair from ' || t.name || '.', 'tournament', t.id);
end $$;
revoke execute on function public.expire_entries(uuid), public.register_pair(uuid, text), public.answer_entry(uuid, boolean), public.withdraw_entry(uuid) from public, anon;
grant execute on function public.expire_entries(uuid), public.register_pair(uuid, text), public.answer_entry(uuid, boolean), public.withdraw_entry(uuid) to authenticated;
```

- [ ] Run; expect section 3 as commented (the "full division" check is exercised in Task 4 once there are 4 pairs). Commit `0017 C: pair registration with partner accept, 48-hour hold, gating by points`.

---

### Task 4: Migration part D — generate the round robin and schedule it

**Produces:** `generate_matches(tournament)`; `court_busy` and `court_busy_times` count `tournament_blocks`.

- [ ] Append test section 4:

```sql
-- ---------------------------------------------------------------- 4. generating matches: round robin, scheduled on free courts, blocking them
-- fill division 1 to 4 pairs with new CH players around 1200
do $$ declare i int; begin
  for i in 1..6 loop
    insert into auth.users (id,email,email_confirmed_at) values (('00000000-0000-0000-0000-0000000000c' || i)::uuid, 'c' || i || '@x.ch', now());
    insert into players (coach_id,name,email,level,user_id) select id, 'C' || i || ' Player', 'c' || i || '@x.ch', 4.5, ('00000000-0000-0000-0000-0000000000c' || i)::uuid from coaches where email = 'anna@x.ch';
  end loop; end $$;
do $$ declare i int; begin
  for i in 1..6 loop
    perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000c' || i, true);
    perform public.ensure_competitor();
  end loop; end $$;
reset request.jwt.claim.sub;
select tag as tag_c2 from competitors c join auth.users u on u.id = c.user_id where u.email = 'c2@x.ch' \gset
select tag as tag_c4 from competitors c join auth.users u on u.id = c.user_id where u.email = 'c4@x.ch' \gset
select tag as tag_c6 from competitors c join auth.users u on u.id = c.user_id where u.email = 'c6@x.ch' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
select public.register_pair(:'div1', :'tag_c2') as e6 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c2';
select public.answer_entry(:'e6', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.register_pair(:'div1', :'tag_c4') as e7 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c4';
select public.answer_entry(:'e7', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c5';
select public.register_pair(:'div1', :'tag_c6') as e8 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c6';
select public.answer_entry(:'e8', true);
reset role;
select '4 division 1 full' t, count(*) from entries where division_id = :'div1' and status = 'accepted';   -- 4
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.register_pair(:'div1', :'tag_c2');     -- ERROR: Marco B needs 1100 points for Division 1.  (floor first; a full-division message is tested below)
reset role;
-- a rental sits on Court 1 at 09:00 on day 1: the generator must not use that slot
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
insert into rentals (court_id,day,start_time,duration,name) values (:'ca1', current_date+14, '09:00', 60, 'Early bird');
select public.generate_matches(:'t1');               -- ERROR: Close registration first.
select public.close_registration(:'t1');
select public.generate_matches(:'t1');
select '4 generated' t, status from tournaments where id = :'t1';   -- generated
select '4 six matches in division 1' t, count(*) from matches where division_id = :'div1';   -- 6
select '4 one match in division 2' t, count(*) from matches where division_id = :'div2';     -- 1
select '4 no pair twice in a slot' t, count(*) from (
  select m.day, m.start_time, e from matches m, unnest(array[m.entry_a, m.entry_b]) e where m.tournament_id = :'t1' group by 1,2,3 having count(*) > 1) x;   -- 0
select '4 rental slot avoided' t, count(*) from matches where tournament_id = :'t1' and court_id = :'ca1' and day = current_date+14 and start_time = '09:00';   -- 0
select '4 blocks match the matches' t, count(*) = (select count(*) from matches where tournament_id = :'t1') as ok from tournament_blocks where tournament_id = :'t1';
select '4 all inside the hours' t, bool_and(start_time >= '09:00' and start_time::interval + make_interval(mins => duration) <= '13:00'::interval) from matches where tournament_id = :'t1';   -- t
select '4 every match has a court of the tournament' t, bool_and(court_id = any(array[:'ca1'::uuid, :'ca2'::uuid])) from matches where tournament_id = :'t1';   -- t
-- the blocked time refuses a rental and a session
insert into rentals (court_id,day,start_time,duration,name) select court_id, day, start_time, 60, 'Clash' from matches where tournament_id = :'t1' limit 1;   -- ERROR: That court is taken then by a tournament match.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into slots (coach_id,day,start_time,duration,status,court_id) select :'ca', day, start_time, 60, 'draft', court_id from matches where tournament_id = :'t1' limit 1;   -- ERROR: That court is taken then by a tournament match.
select '4 coach sees the blocks as busy' t, count(*) > 0 as ok from court_busy_times where kind = 'tournament';
reset role;
-- a tournament with too little court time refuses instead of half-scheduling
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.create_tournament(:'prov_a', :'place_a1', 'Tiny', array[current_date+21], '09:00', '10:00', array[:'ca2'::uuid], 60, 1, 6, false, now() + interval '7 days', '[{"name":"D","min":0,"max":9999,"pairs":4}]') as t3 \gset
select public.publish_tournament(:'t3');
select id as div3 from divisions where tournament_id = :'t3' \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
select public.register_pair(:'div3', :'tag_c2') as e9 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c2';
select public.answer_entry(:'e9', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.register_pair(:'div3', :'tag_c4') as e10 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c4';
select public.answer_entry(:'e10', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c5';
select public.register_pair(:'div3', :'tag_c6') as e11 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c6';
select public.answer_entry(:'e11', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.close_registration(:'t3');
select public.generate_matches(:'t3');               -- ERROR: Not enough court time: 3 matches need 3 slots, there is 1. Add a day, a court or shorten the matches.
select '4 tiny still closed, nothing scheduled' t, status, (select count(*) from matches where tournament_id = :'t3') as n from tournaments where id = :'t3';   -- closed | 0
reset role;
```

- [ ] Run → `function public.generate_matches … does not exist`. Append part D:

```sql
-- ---------------------------------------------------------------- D. the draw and the schedule
-- tournament matches block their court like a session or a rental
create or replace function public.court_busy(p_court uuid, p_day date, p_start time, p_duration int, p_skip_slot uuid default null, p_skip_rental uuid default null)
returns text language sql stable security definer set search_path = public as $$
  select x from (
    select split_part(c.name, ' ', 1) || '''s session' as x
    from slots s join coaches c on c.id = s.coach_id
    where s.court_id = p_court and s.day = p_day and (p_skip_slot is null or s.id <> p_skip_slot)
      and s.start_time < p_start + make_interval(mins => p_duration) and p_start < s.start_time + make_interval(mins => s.duration)
    union all
    select 'a rental (' || r.name || ')'
    from rentals r
    where r.court_id = p_court and r.day = p_day and (p_skip_rental is null or r.id <> p_skip_rental)
      and r.start_time < p_start + make_interval(mins => p_duration) and p_start < r.start_time + make_interval(mins => r.duration)
    union all
    select 'a tournament match'
    from tournament_blocks b
    where b.court_id = p_court and b.day = p_day
      and b.start_time < p_start + make_interval(mins => p_duration) and p_start < b.start_time + make_interval(mins => b.duration)
  ) t limit 1
$$;
create or replace view public.court_busy_times with (security_invoker = false) as
  select s.court_id, s.day, s.start_time, s.duration, 'session'::text as kind
  from public.slots s where s.day >= current_date - 1 and s.court_id in (select id from public.courts where place_id in (select public.visible_place_ids()))
  union all
  select r.court_id, r.day, r.start_time, r.duration, 'rental'
  from public.rentals r where r.day >= current_date - 1 and r.court_id in (select id from public.courts where place_id in (select public.visible_place_ids()))
  union all
  select b.court_id, b.day, b.start_time, b.duration, 'tournament'
  from public.tournament_blocks b where b.day >= current_date - 1 and b.court_id in (select id from public.courts where place_id in (select public.visible_place_ids()));

-- Round robin per division (circle method), then every match gets a day, a start time and a court.
-- Slots are walked in order (day, time, court); a slot is skipped when the court is taken by anything else,
-- and a match only goes into a time where neither pair is already playing. Divisions are interleaved round by
-- round so that every division advances at a similar pace. Refuses when the matches don't fit.
create or replace function public.generate_matches(p_tournament uuid) returns int
language plpgsql security definer set search_path = public as $$
declare t tournaments; d divisions; ids uuid[]; n int; r int; i int; home uuid; away uuid; dropped record;
        total int := 0; placed int := 0; slots int := 0; day date; tm time; ct uuid; mrec record; ok boolean;
begin
  select * into t from tournaments where id = p_tournament and place_id in (select public.my_place_ids()) for update;
  if t.id is null then raise exception 'Not your tournament.'; end if;
  if t.status = 'open' and t.registration_until <= now() then update tournaments set status = 'closed' where id = t.id; t.status := 'closed'; end if;
  if t.status <> 'closed' then raise exception 'Close registration first.'; end if;
  perform public.expire_entries(t.id);
  -- the draw, into a temp table
  create temp table draw (division_id uuid, round int, ea uuid, eb uuid, day date, start_time time, court_id uuid) on commit drop;
  for d in select * from divisions where tournament_id = t.id order by position loop
    ids := array(select id from entries where division_id = d.id and status = 'accepted' order by created_at);
    n := cardinality(ids);
    if n < 2 then
      for dropped in select * from entries where division_id = d.id and status = 'accepted' loop
        update entries set status = 'dropped', answered_at = now() where id = dropped.id;
        perform public.notify_competitor(dropped.p1, 'tourney_dropped', d.name || ' at ' || t.name || ' did not get enough pairs and was cancelled.', 'tournament', t.id);
        perform public.notify_competitor(dropped.p2, 'tourney_dropped', d.name || ' at ' || t.name || ' did not get enough pairs and was cancelled.', 'tournament', t.id);
      end loop;
      continue;
    end if;
    if n % 2 = 1 then ids := ids || null::uuid; n := n + 1; end if;
    for r in 1..n-1 loop
      for i in 1..n/2 loop
        home := ids[i]; away := ids[n + 1 - i];
        if home is not null and away is not null then
          insert into draw (division_id, round, ea, eb) values (d.id, r, home, away); total := total + 1;
        end if;
      end loop;
      ids := ids[1:1] || ids[n:n] || ids[2:n-1];   -- rotate all but the first
    end loop;
  end loop;
  if total = 0 then raise exception 'No division has two pairs.'; end if;
  -- the slots
  foreach day in array t.days loop
    tm := t.day_start;
    while tm::interval + make_interval(mins => t.match_minutes) <= t.day_end::interval loop
      foreach ct in array t.court_ids loop
        if public.court_busy(ct, day, tm, t.match_minutes, null, null) is null then
          slots := slots + 1;
          -- first unscheduled match, lowest round first, whose pairs are free at this time
          select dr.ctid into mrec from draw dr
            where dr.day is null
              and not exists (select 1 from draw x where x.day = day and x.start_time = tm and (x.ea in (dr.ea, dr.eb) or x.eb in (dr.ea, dr.eb)))
            order by dr.round, dr.division_id limit 1;
          if mrec.ctid is not null then
            update draw set day = generate_matches.day, start_time = tm, court_id = ct where ctid = mrec.ctid;
            placed := placed + 1;
          end if;
        end if;
      end loop;
      tm := tm + make_interval(mins => t.match_minutes);
    end loop;
  end loop;
  if placed < total then
    raise exception 'Not enough court time: % matches need % slots, there is %. Add a day, a court or shorten the matches.', total, total, slots;
  end if;
  insert into matches (tournament_id, division_id, round, entry_a, entry_b, court_id, day, start_time, duration)
    select t.id, division_id, round, ea, eb, court_id, day, start_time, t.match_minutes from draw;
  insert into tournament_blocks (tournament_id, match_id, court_id, day, start_time, duration)
    select t.id, m.id, m.court_id, m.day, m.start_time, m.duration from matches m where m.tournament_id = t.id;
  update tournaments set status = 'generated' where id = t.id;
  -- tell everyone who plays
  perform public.notify_competitor(x, 'tourney_matches', 'Your matches for ' || t.name || ' are set. See the Tournaments tab.', 'tournament', t.id)
    from (select distinct unnest(array[e.p1, e.p2]) x from entries e join divisions dv on dv.id = e.division_id where dv.tournament_id = t.id and e.status = 'accepted') p;
  return total;
end $$;
revoke execute on function public.generate_matches(uuid) from public, anon;
grant execute on function public.generate_matches(uuid) to authenticated;
do $$
declare x text;
begin
  foreach x in array array['competitors','tournaments','divisions','entries','matches','tournament_blocks'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = x) then
      execute format('alter publication supabase_realtime add table public.%I', x);
    end if;
  end loop;
end $$;
```

Note: `select dr.ctid into mrec` needs `mrec record` holding a ctid; if plpgsql complains, select `ctid` into a `tid` variable instead. The error text in the "Tiny" test uses `slots` as counted by free slots (1 here).

- [ ] Run section 4 against the comments. Full regression: `for t in rls_test coaches_test courts_test desk_test moves_test overlap_test flows_test ticks_test drafts_test providers_test; …` (known expected negatives as in the providers plan). Commit `0017 D: round-robin draw, court scheduling, tournament blocks in court_busy`.

---

### Task 5: Loader and types for tournament data

**Files:** `src/lib/types.ts`, create `src/lib/tournaments.ts`.

- Types: `Competitor` (full row), `CompetitorCard`, `Tournament`, `Division`, `Entry`, `Match`, `TBlock`.
- `src/lib/tournaments.ts`: `export type TData = { me: Competitor | null; tournaments: Tournament[]; divisions: Division[]; entries: Entry[]; matches: Match[]; cards: Record<string, CompetitorCard> }` and `export async function loadTournaments(): Promise<TData>` reading `competitors` (own row via `select * limit 1`), `tournaments` (ordered by `days[1]`), `divisions`, `entries`, `matches`, and `competitor_cards` for every competitor id that appears in entries. `export function useTournaments()` hook: state + `reload` + realtime subscription on `postgres_changes` for those tables (or simply reuse the app's `reload` wiring by calling `loadTournaments` on mount and on a 400 ms-debounced channel event). Helpers: `divisionsOf(t)`, `entriesOf(div)`, `pairName(cards, entry)` → "Lena & Nora", `myEntry(td, tournamentId)`, `eligibility(me, div, partnerRating?)` → `{ ok: boolean; why?: string }` mirroring the server messages.
- `npm run build` green. Commit.

### Task 6: Shared Tournaments page for players and coaches

**Files:** create `src/shared/Tournaments.tsx`; modify `src/player/PlayerApp.tsx`, `src/coach/CoachApp.tsx`, `src/ui/kit.tsx` (icon `trophy`), `src/styles.css` if needed.

- Nav item `{ to: '/tournaments', label: 'Tournaments', icon: 'trophy' }` in both apps, route `<TournamentsPage />`.
- `ProfileCard`: if `me` is null → "Get your player ID" button calling `ensure_competitor` then reload; else tag (copy button → toast), rating, matches played, country/city editable (`set_my_region`).
- `Upcoming`: tournaments with status `open` and deadline ahead; card shows provider/place name (from `places`/`providers` tables, readable), days, deadline, divisions with floor–ceiling, "n of m pairs", my eligibility text; "Register" per division opens `RegisterSheet` (partner tag input, `find_competitor` on blur shows the partner's card and the pair's average vs ceiling, then `register_pair`).
- `MyEntries`: entries where I'm p1 or p2 and status pending/accepted: pending invites to me show Accept / Decline (`answer_entry`); my own pending show "Waiting for Nora · expires in 31 h"; accepted show "In · Division 1" with Withdraw (`withdraw_entry`) while the tournament is open/closed.
- `MySchedule`: for tournaments with status generated/finished where I'm in an accepted entry: matches with round, day, time, court, opponents' names. Score entry is plan 2; show "Scores open after the tournament starts".
- Build green; commit.

### Task 7: Desk Tournaments page

**Files:** create `src/desk/Tournaments.tsx`; modify `src/desk/DeskApp.tsx` (replace the placeholder route), `src/desk/Places.tsx` (region panel).

- Region panel at the top of Places: country (2-letter select of a short list: CH, DE, AT, ES, IT, FR, NL, other = text) and city, `set_provider_region`. Only for provider-wide admins.
- Tournaments list grouped by status. **New tournament** sheet: name, place (my places), days (date inputs, add/remove), day start/end (selects from `TIMES`), courts (checkboxes of that place's courts), match length, best of 1/3, games per set, tie-break switch, registration deadline (datetime-local), divisions editor (rows: name, floor, ceiling, pairs; add/remove). Save as draft → `create_tournament`; Edit (draft only) → `update_tournament`; Delete draft.
- Tournament panel: status pill; Publish (draft), Close registration (open), Generate matches (closed), Close tournament (disabled, "plan 2"); per division: entries with pair names, status, rating average; after generation the match table (round, day, time, court, pairs).
- Build green; commit.

### Task 8: Docs, status, final check, PR

- README: new section "Tournaments" (two paragraphs: what the desk does, what players do; the rating formula; `supabase/migrations/0017_tournaments.sql` entry; test list gets `tournaments_test.sql`). `.claude/status.md`. Full DB suite + build. Push branch, `gh pr create` with the usual footer.
