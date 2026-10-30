# Providers and Places Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A provider (e.g. "JPadel") owns places, each with courts, opening hours and its own calendar; the desk adds coaches, coaches pick the place per training, coach referrals go away.

**Architecture:** One migration (`0016_providers.sql`, written in four parts, one per DB task) adds `providers`, `places`, `provider_coaches`, puts every court under a place and every desk admin under a provider (optionally one place), rewrites the desk's read policies to be provider/place-scoped, and replaces `invite_coach` with desk-only functions. The React app gains a "selected place" in the data context, a reusable `PickTitle` control (a heading that opens a sheet of choices when there is more than one), a desk Places page, and place-aware court pickers.

**Tech Stack:** Postgres (Supabase, RLS, SECURITY DEFINER functions, triggers), React 18 + TypeScript + Vite, tests via `supabase/tests/fresh.sh <file>.sql` against the docker `bandeja_pg` container.

**Spec:** `docs/superpowers/specs/2026-10-30-providers-places-design.md`

## Global Constraints

- New table → `enable row level security`, policies, `grant ... to authenticated`. Never grant anything to `anon`. (CLAUDE.md)
- Functions the app calls: `grant execute ... to authenticated`; trigger functions: `revoke execute ... from public, anon, authenticated`.
- Rules players/desk must not bypass live in SECURITY DEFINER functions with explicit caller checks.
- Triggers run in alphabetical order by name: `fill_slot_court` must stay before `guard_*`.
- `\gset` lines in tests must have no trailing comment. Tests run with `\set ON_ERROR_STOP 0` and assert expected errors in comments.
- UI copy: plain, short sentences. Tap-to-pick over typing for the coach.
- `npm run build` (tsc + vite) must pass before every commit that touches `src/`.
- Work on branch `providers`. Do not push to `main`. Never run anything against production.
- Keep the table name `venue_admins` and the function `is_venue_admin()` (the spec's "provider_admins" is a rename only; skipping it avoids touching the auth-linking trigger chain). Record this as a ruling in the ledger.

## Review Focus

1. A desk admin tied to one place must not see or rent the provider's other place's courts, even through `court_busy_times`, `moves` or `slots`. Pinned in Task 2 ("place-tied admin").
2. A coach at two providers: a slot at A and a slot at B at the same time must be refused; a slot at B must be invisible to desk A. Pinned in Task 3.
3. Removing a coach must cancel only *future* sessions on *that provider's* courts, and notify the players; past sessions and other providers' sessions stay. Pinned in Task 3.
4. A session or rental ending after the place closes (e.g. 22:00 + 90 min with close 23:00) must be refused with the place's hours in the message; existing rows outside new hours must survive `set_place_hours`. Pinned in Task 4.
5. `accept_requests` for an off-day request must put the session on a free court of the coach's *selected place*, never on another place's court. Pinned in Task 4.

---

### Task 1: Migration part A — providers, places, provider_coaches, visibility

**Files:**
- Create: `supabase/migrations/0016_providers.sql`
- Create: `supabase/tests/providers_test.sql`
- Modify: `docs/superpowers/specs/2026-10-30-providers-places-design.md` (one line: table stays `venue_admins`)

**Interfaces:**
- Produces: tables `providers(id,name)`, `places(id,provider_id,name,timezone,open_time,close_time,position)`, `provider_coaches(provider_id,coach_id,status,added_by)`, `courts.place_id`, `courts.position`, `venue_admins.provider_id`, `venue_admins.place_id`; functions `my_provider_ids()`, `is_provider_admin(uuid)`, `my_place_ids()`, `my_coach_provider_ids()`, `visible_provider_ids()`, `visible_place_ids()`, `desk_coach_ids()`, `desk_court_ids()`, `desk_slot_ids()`.

- [ ] **Step 1: Create the branch and write the failing test**

```bash
git checkout -b providers
```

`supabase/tests/providers_test.sql`:

```sql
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
```

- [ ] **Step 2: Run it to see it fail**

Run: `supabase/tests/fresh.sh providers_test.sql 2>&1 | grep -v NOTICE | head -20`
Expected: `ERROR:  relation "providers" does not exist` on the first `\gset`, then cascading errors.

- [ ] **Step 3: Write part A of the migration**

`supabase/migrations/0016_providers.sql`:

```sql
-- 0016: providers and places. A provider (e.g. "JPadel") owns places; each place has courts and opening hours.
-- The desk belongs to a provider (optionally to one place of it) and adds coaches; coaches may work for several
-- providers and pick the place per session; players belong to their coach. Coach referrals are removed.
-- The admin table keeps its old name venue_admins (the auth-linking triggers depend on it).

-- ---------------------------------------------------------------- A. tables
create table public.providers (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (length(trim(name)) >= 2),
  created_at timestamptz not null default now()
);
create table public.places (
  id          uuid primary key default gen_random_uuid(),
  provider_id uuid not null references public.providers(id) on delete cascade,
  name        text not null check (length(trim(name)) >= 2),
  timezone    text not null default 'Europe/Zurich',
  open_time   time not null default '06:00',
  close_time  time not null default '23:00',
  position    int  not null default 0,
  created_at  timestamptz not null default now(),
  check (open_time < close_time)
);
create table public.provider_coaches (
  provider_id uuid not null references public.providers(id) on delete cascade,
  coach_id    uuid not null references public.coaches(id) on delete cascade,
  status      text not null default 'active' check (status in ('invited','active')),
  added_by    uuid references public.venue_admins(id) on delete set null,
  created_at  timestamptz not null default now(),
  primary key (provider_id, coach_id)
);
alter table public.providers enable row level security;
alter table public.places enable row level security;
alter table public.provider_coaches enable row level security;

-- everything that exists today goes under one provider with one place
insert into public.providers (name) values ('Bandeja');
insert into public.places (provider_id, name) select id, 'Bandeja' from public.providers;
alter table public.courts add column place_id uuid references public.places(id) on delete cascade;
alter table public.courts add column position int not null default 0;
update public.courts set place_id = (select id from public.places limit 1);
alter table public.courts alter column place_id set not null;
alter table public.venue_admins add column provider_id uuid references public.providers(id) on delete cascade;
alter table public.venue_admins add column place_id uuid references public.places(id) on delete set null;   -- null = whole provider
update public.venue_admins set provider_id = (select id from public.providers limit 1);
alter table public.venue_admins alter column provider_id set not null;
insert into public.provider_coaches (provider_id, coach_id) select (select id from public.providers limit 1), id from public.coaches;

-- ---------------------------------------------------------------- A. who is where
create or replace function public.my_provider_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select provider_id from venue_admins where user_id = auth.uid()
$$;
-- admin of the whole provider (not tied to one place)
create or replace function public.is_provider_admin(p uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from venue_admins where user_id = auth.uid() and provider_id = p and place_id is null)
$$;
create or replace function public.my_place_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select p.id from places p join venue_admins a on a.provider_id = p.provider_id
  where a.user_id = auth.uid() and (a.place_id is null or a.place_id = p.id)
$$;
-- providers my coach accounts work for
create or replace function public.my_coach_provider_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select provider_id from provider_coaches where status = 'active' and coach_id in (select public.my_coach_ids())
$$;
-- providers I may know about: as desk, as coach (invitations included, so the name can be shown), as player of a coach
create or replace function public.visible_provider_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select public.my_provider_ids()
  union select provider_id from provider_coaches where coach_id in (select public.my_coach_ids())
  union select provider_id from provider_coaches where status = 'active' and coach_id in (select public.my_coaches_as_player())
$$;
-- places I may see: the ones I administer, and every place of the providers I coach for or train at
create or replace function public.visible_place_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select public.my_place_ids()
  union select p.id from places p where p.provider_id in (
    select provider_id from provider_coaches where status = 'active'
      and (coach_id in (select public.my_coach_ids()) or coach_id in (select public.my_coaches_as_player())))
$$;
-- what the desk may read, by coach / court / slot
create or replace function public.desk_coach_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select coach_id from provider_coaches where provider_id in (select public.my_provider_ids())
$$;
create or replace function public.desk_court_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select id from courts where place_id in (select public.my_place_ids())
$$;
create or replace function public.desk_slot_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select id from slots where court_id in (select public.desk_court_ids())
$$;

create policy providers_read on public.providers for select to authenticated using (id in (select public.visible_provider_ids()));
create policy places_read on public.places for select to authenticated using (id in (select public.visible_place_ids()));
drop policy courts_read on public.courts;
create policy courts_read on public.courts for select to authenticated using (place_id in (select public.visible_place_ids()));
create policy provider_coaches_read on public.provider_coaches for select to authenticated
  using (coach_id in (select public.my_coach_ids()) or provider_id in (select public.my_provider_ids()));
grant select on public.providers, public.places, public.provider_coaches to authenticated;

-- the busy-times view only shows courts the caller may see
create or replace view public.court_busy_times with (security_invoker = false) as
  select s.court_id, s.day, s.start_time, s.duration, 'session'::text as kind
  from public.slots s where s.day >= current_date - 1 and s.court_id in (select id from public.courts where place_id in (select public.visible_place_ids()))
  union all
  select r.court_id, r.day, r.start_time, r.duration, 'rental'
  from public.rentals r where r.day >= current_date - 1 and r.court_id in (select id from public.courts where place_id in (select public.visible_place_ids()));

-- a coach created in the SQL editor joins the first provider; add_coach_to_provider (part C) links its own
create or replace function public.link_new_coach() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null and not exists (select 1 from provider_coaches where coach_id = new.id) then
    insert into provider_coaches (provider_id, coach_id) select id, new.id from providers order by created_at limit 1;
  end if;
  return null;
end $$;
create trigger link_new_coach after insert on public.coaches for each row execute function public.link_new_coach();

-- Run in the SQL editor:  select public.add_venue_admin('desk@email.com', 'JPadel');          -- whole provider (created if new)
--                         select public.add_venue_admin('x@email.com', 'JPadel', 'Oerlikon');  -- one place of it
drop function public.add_venue_admin(text);
create or replace function public.add_venue_admin(p_email text, p_provider text default null, p_place text default null) returns void
language plpgsql security definer set search_path = public as $$
declare pid uuid; plid uuid;
begin
  if p_provider is null then select id into pid from providers order by created_at limit 1;
  else
    select id into pid from providers where lower(name) = lower(trim(p_provider));
    if pid is null then
      insert into providers (name) values (trim(p_provider)) returning id into pid;
      insert into places (provider_id, name) values (pid, trim(p_provider));
    end if;
  end if;
  if p_place is not null then
    select id into plid from places where provider_id = pid and lower(name) = lower(trim(p_place));
    if plid is null then raise exception 'No place called % at that provider.', p_place; end if;
  end if;
  insert into venue_admins (email, provider_id, place_id) values (lower(trim(p_email)), pid, plid)
    on conflict (email) do update set provider_id = excluded.provider_id, place_id = excluded.place_id;
end $$;
revoke execute on function public.add_venue_admin(text, text, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- A. grants
revoke execute on function public.my_provider_ids(), public.is_provider_admin(uuid), public.my_place_ids(), public.my_coach_provider_ids(),
  public.visible_provider_ids(), public.visible_place_ids(), public.desk_coach_ids(), public.desk_court_ids(), public.desk_slot_ids() from public, anon;
grant execute on function public.my_provider_ids(), public.is_provider_admin(uuid), public.my_place_ids(), public.my_coach_provider_ids(),
  public.visible_provider_ids(), public.visible_place_ids(), public.desk_coach_ids(), public.desk_court_ids(), public.desk_slot_ids() to authenticated;
revoke execute on function public.link_new_coach() from public, anon, authenticated;
```

- [ ] **Step 4: Run the test**

Run: `supabase/tests/fresh.sh providers_test.sql 2>&1 | grep -v NOTICE`
Expected, in order:
```
1 five courts under the default place | t
1 existing desk admin under the default provider | 0
1 create_coach links to the first provider | t
2 desk A sees only A places | Bandeja
2 desk A sees 5 courts | 5
2 desk A sees only provider A | Bandeja
2 desk B sees both B places | JPadel,Oerlikon
2 desk B sees 3 courts | 3
2 place admin sees one place | Oerlikon
2 place admin sees 2 courts | 2
2 place admin sees provider name | JPadel
2 bruno sees B places | JPadel,Oerlikon
2 bruno sees own link | 1
2 lena (player of A) sees A places | Bandeja
2 lena sees 5 courts | 5
2 lena busy view limited to A | 0
```
If `court_busy_times` fails with "cannot drop columns from view", replace `create or replace view` with `drop view public.court_busy_times; create view ...` and re-grant (`revoke all on public.court_busy_times from anon; grant select on public.court_busy_times to authenticated;`).

- [ ] **Step 5: Run the existing suites for regressions**

Run: `for t in rls_test desk_test courts_test moves_test overlap_test ticks_test; do echo "== $t"; supabase/tests/fresh.sh $t.sql 2>&1 | grep -v "NOTICE\|WARNING\|HINT" | grep -i " f$\|^f$\|does not exist\|syntax error"; done`
Expected: no output except the known pre-existing `Nora F | f` line in rls_test (a player name, not a failure).

- [ ] **Step 6: Edit the spec line and commit**

In the spec, under `## Data`, change `venue_admins      → renamed provider_admins; + provider_id ...` to `venue_admins      keeps its name; + provider_id not null → providers; + place_id null → places (null = whole provider)`.

```bash
git add supabase/migrations/0016_providers.sql supabase/tests/providers_test.sql docs/superpowers/specs/2026-10-30-providers-places-design.md
git commit -m "0016 A: providers, places, provider_coaches; courts under places; desk admins under providers; visibility helpers"
```

---

### Task 2: Migration part B — desk reads only its provider and places

**Files:**
- Modify: `supabase/migrations/0016_providers.sql` (append)
- Modify: `supabase/tests/providers_test.sql` (append section 3)

**Interfaces:**
- Consumes: `desk_coach_ids()`, `desk_court_ids()`, `desk_slot_ids()`, `my_place_ids()` from Task 1.
- Produces: provider-scoped desk policies; `propose_move` and `cancel_move` check the court is at one of the caller's places.

- [ ] **Step 1: Append the failing test (section 3)**

```sql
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
```

- [ ] **Step 2: Run it to see it fail**

Run: `supabase/tests/fresh.sh providers_test.sql 2>&1 | grep "^3 "`
Expected: `3 desk A sees its coach only | Anna,Bruno`, `3 desk A sees A sessions only | 3` (the old `is_venue_admin()` policies show everything), and the rental into `cb1` by desk A succeeds instead of erroring.

- [ ] **Step 3: Append part B to the migration**

```sql
-- ---------------------------------------------------------------- B. the desk reads its provider (coaches, players) and its places (courts, sessions, rentals, moves)
drop policy coaches_desk_read       on public.coaches;
drop policy players_desk_read       on public.players;
drop policy slots_desk_read         on public.slots;
drop policy slot_party_desk_read    on public.slot_party;
drop policy requests_desk_read      on public.booking_requests;
drop policy request_party_desk_read on public.request_party;
drop policy groups_desk_read        on public.groups;
drop policy group_members_desk_read on public.group_members;
drop policy work_days_desk_read     on public.work_days;
drop policy rentals_desk            on public.rentals;
drop policy moves_desk_read         on public.moves;
drop policy venue_admins_read       on public.venue_admins;
create policy coaches_desk_read       on public.coaches          for select to authenticated using (id in (select public.desk_coach_ids()));
create policy players_desk_read       on public.players          for select to authenticated using (coach_id in (select public.desk_coach_ids()));
create policy slots_desk_read         on public.slots            for select to authenticated using (court_id in (select public.desk_court_ids()));
create policy slot_party_desk_read    on public.slot_party       for select to authenticated using (slot_id in (select public.desk_slot_ids()));
create policy requests_desk_read      on public.booking_requests for select to authenticated using (coach_id in (select public.desk_coach_ids()));
create policy request_party_desk_read on public.request_party    for select to authenticated using (coach_id in (select public.desk_coach_ids()));
create policy groups_desk_read        on public.groups           for select to authenticated using (coach_id in (select public.desk_coach_ids()));
create policy group_members_desk_read on public.group_members    for select to authenticated using (coach_id in (select public.desk_coach_ids()));
create policy work_days_desk_read     on public.work_days        for select to authenticated using (coach_id in (select public.desk_coach_ids()));
create policy rentals_desk            on public.rentals          for all    to authenticated using (court_id in (select public.desk_court_ids())) with check (court_id in (select public.desk_court_ids()));
create policy moves_desk_read         on public.moves            for select to authenticated using (slot_id in (select public.desk_slot_ids()));
create policy venue_admins_read       on public.venue_admins     for select to authenticated using (provider_id in (select public.my_provider_ids()));

-- the desk moves sessions only between courts at its own places
create or replace function public.propose_move(p_slot uuid, p_day date, p_time time, p_court uuid, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s slots; who text; mid uuid;
begin
  if not public.is_venue_admin() then raise exception 'Only the desk can propose a move.'; end if;
  select * into s from slots where id = p_slot for update;
  if s.id is null then raise exception 'That session no longer exists.'; end if;
  if s.court_id not in (select public.desk_court_ids()) then raise exception 'Not allowed.'; end if;
  if p_day is null or p_time is null or p_court is null then raise exception 'Pick a day, a time and a court.'; end if;
  if p_court not in (select public.desk_court_ids()) then raise exception 'That court is not at your place.'; end if;
  if s.status = 'draft' then raise exception 'That slot is still a draft.'; end if;
  if (s.day + s.start_time) < public.coach_now(s.coach_id) then raise exception 'That session is already over.'; end if;
  if (p_day + p_time) < public.coach_now(s.coach_id) then raise exception 'Pick a time that is still ahead.'; end if;
  if s.day = p_day and s.start_time = p_time and s.court_id = p_court then raise exception 'That is where the session already is.'; end if;
  if public.coach_busy(s.coach_id, p_day, p_time, s.duration, s.id) is not null then raise exception 'The coach already has a session then.'; end if;
  who := public.court_busy(p_court, p_day, p_time, s.duration, s.id, null);
  if who is not null then raise exception 'That court is taken then by %.', who; end if;
  if exists (select 1 from moves where slot_id = s.id and status = 'open') then raise exception 'There is already an open move for that session.'; end if;
  insert into moves (slot_id, coach_id, to_day, to_time, to_court_id, note, created_by)
    values (s.id, s.coach_id, p_day, p_time, p_court, nullif(trim(coalesce(p_note, '')), ''), auth.uid()) returning id into mid;
  return mid;
end $$;
create or replace function public.cancel_move(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_venue_admin() then raise exception 'Only the desk can cancel a move.'; end if;
  update moves set status = 'cancelled', answered_at = now() where id = p_id and status = 'open' and slot_id in (select public.desk_slot_ids());
end $$;
```

- [ ] **Step 4: Run the test**

Run: `supabase/tests/fresh.sh providers_test.sql 2>&1 | grep -v NOTICE | sed -n '/^3 /p;/ERROR/p' | tail -14`
Expected:
```
3 desk A sees its coach only | Anna
3 desk A sees A sessions only | 1
3 desk A sees A players | 1
ERROR:  new row violates row-level security policy for table "rentals"
ERROR:  Not allowed.
ERROR:  That court is not at your place.
3 place admin sees provider coaches | Bruno
3 place admin sees Oerlikon sessions only | 1
ERROR:  new row violates row-level security policy for table "rentals"
3 place admin rents at own place | 1
3 place admin moves within own place | t
3 desk B sees both places sessions | 2
3 desk B sees the Oerlikon move | 1
```

- [ ] **Step 5: Regressions and commit**

Run: `for t in desk_test moves_test courts_test overlap_test flows_test; do echo "== $t"; supabase/tests/fresh.sh $t.sql 2>&1 | grep -v "NOTICE\|WARNING\|HINT" | grep -i " f$\|^f$\|does not exist\|syntax error"; done`
Expected: no output. (Existing desks are provider-wide admins of the default provider, so they still see everything in those tests.)

```bash
git add supabase/migrations/0016_providers.sql supabase/tests/providers_test.sql
git commit -m "0016 B: desk policies scoped to the admin's provider and places; moves only between own courts"
```

---

### Task 3: Migration part C — desk adds and removes coaches; referrals removed

**Files:**
- Modify: `supabase/migrations/0016_providers.sql` (append)
- Modify: `supabase/tests/providers_test.sql` (append section 4)
- Modify: `supabase/tests/coaches_test.sql`, `supabase/tests/desk_test.sql`, `supabase/tests/flows_test.sql` (replace `invite_coach` / `invited_by` / `invited_coaches`)

**Interfaces:**
- Produces: `add_coach_to_provider(p_provider uuid, p_email text, p_name text default null) returns uuid`, `remove_coach_from_provider(p_provider uuid, p_coach uuid) returns int` (sessions cancelled), `accept_provider(p_provider uuid)`, `decline_provider(p_provider uuid)`. Drops `invite_coach`, `invited_coaches`, `coaches.invited_by`.

- [ ] **Step 1: Append the failing test (section 4)**

```sql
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
select '4 desk A does not see bruno yet' t, count(*) from coaches where id = :'cb';     -- 0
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
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'18:00',60,'open',:'ca1');   -- ERROR: You already have a session then.
insert into slots (coach_id,day,start_time,duration,status,court_id) values (:'cb',current_date+3,'10:00',60,'open',:'ca1');
insert into slots (coach_id,day,start_time,duration,status,court_id,booked_by) values (:'cb',current_date+4,'10:00',60,'booked',:'ca1',(select id from players where email='lena@x.ch'));   -- ERROR: Not your player.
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
```

- [ ] **Step 2: Run it to see it fail**

Run: `supabase/tests/fresh.sh providers_test.sql 2>&1 | grep -c "function public.add_coach_to_provider.*does not exist"`
Expected: a number ≥ 1.

- [ ] **Step 3: Append part C to the migration**

```sql
-- ---------------------------------------------------------------- C. coaches come from the desk; referrals go
drop view public.invited_coaches;
drop function public.invite_coach(text, text);
create or replace function public.guard_coach_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and (new.email is distinct from old.email or new.user_id is distinct from old.user_id) then
    raise exception 'Your email cannot be changed here.';
  end if;
  return new;
end $$;
alter table public.coaches drop column invited_by;

-- The desk adds a coach by email. New email: a coach account is created and linked (they sign up with that email).
-- Existing coach: an invitation they accept in their app; nothing changes until they do.
create or replace function public.add_coach_to_provider(p_provider uuid, p_email text, p_name text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare em text; cid uuid; uid uuid; aid uuid;
begin
  if not public.is_provider_admin(p_provider) then raise exception 'Only the desk can add coaches.'; end if;
  select id into aid from venue_admins where user_id = auth.uid() and provider_id = p_provider limit 1;
  em := lower(trim(coalesce(p_email, '')));
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email.'; end if;
  select id into cid from coaches where email = em;
  if cid is not null then
    if exists (select 1 from provider_coaches where provider_id = p_provider and coach_id = cid) then raise exception 'That coach is already here.'; end if;
    insert into provider_coaches (provider_id, coach_id, status, added_by) values (p_provider, cid, 'invited', aid);
    return cid;
  end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'Enter their name.'; end if;
  if exists (select 1 from players where email = em) then
    raise exception 'That email belongs to a player. One email is either a coach or a player.';
  end if;
  if exists (select 1 from venue_admins where email = em) then raise exception 'That email belongs to the desk.'; end if;
  if exists (select 1 from coach_admins where email = em) then raise exception 'That email already helps run a coach account.'; end if;
  select id into uid from auth.users where lower(email) = em and email_confirmed_at is not null;
  insert into coaches (email, name, user_id) values (em, trim(p_name), uid) returning id into cid;
  perform public.seed_coach_defaults(cid);
  insert into provider_coaches (provider_id, coach_id, status, added_by) values (p_provider, cid, 'active', aid);
  return cid;
end $$;

-- Removing a coach cancels their upcoming sessions on this provider's courts (on_slot_delete tells the players)
-- and drops the link. Sessions at other providers and past sessions are untouched. Returns how many were cancelled.
create or replace function public.remove_coach_from_provider(p_provider uuid, p_coach uuid) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not public.is_provider_admin(p_provider) then raise exception 'Only the desk can remove coaches.'; end if;
  delete from slots s where s.coach_id = p_coach and (s.day + s.start_time) >= public.coach_now(p_coach)
    and s.court_id in (select c.id from courts c join places p on p.id = c.place_id where p.provider_id = p_provider);
  get diagnostics n = row_count;
  delete from provider_coaches where provider_id = p_provider and coach_id = p_coach;
  return n;
end $$;

create or replace function public.accept_provider(p_provider uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update provider_coaches set status = 'active' where provider_id = p_provider and status = 'invited' and coach_id in (select public.my_coach_ids());
  if not found then raise exception 'No invitation from that provider.'; end if;
end $$;
create or replace function public.decline_provider(p_provider uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from provider_coaches where provider_id = p_provider and status = 'invited' and coach_id in (select public.my_coach_ids());
  if not found then raise exception 'No invitation from that provider.'; end if;
end $$;

revoke execute on function public.add_coach_to_provider(uuid, text, text), public.remove_coach_from_provider(uuid, uuid),
  public.accept_provider(uuid), public.decline_provider(uuid) from public, anon;
grant execute on function public.add_coach_to_provider(uuid, text, text), public.remove_coach_from_provider(uuid, uuid),
  public.accept_provider(uuid), public.decline_provider(uuid) to authenticated;
revoke execute on function public.guard_coach_update() from public, anon, authenticated;
```

- [ ] **Step 4: Run the test**

Run: `supabase/tests/fresh.sh providers_test.sql 2>&1 | grep -v NOTICE | sed -n '/^4 /p;/ERROR/p' | tail -30`
Expected `4 …` lines: `active`, `t`, `invited`, `0`, `Bandeja`, `2`, `5`, `1`, `1`, `1`, `1`, `2`, `1`, `0`, `0`, `1`; and errors in this order: `That coach is already here.`, `That email belongs to a player…`, `That email belongs to the desk.`, `Enter their name.`, `Only the desk can add coaches.` (twice), `You already have a session then.`, `Not your player.`, `No invitation from that provider.`.

- [ ] **Step 5: Update the three old tests**

In `supabase/tests/coaches_test.sql`: replace every `public.invite_coach(email, name)` call made by coach A with the comment `-- referrals removed in 0016` and delete the assertions on `invited_coaches` / `invited_by` (lines 14–16, 21–22, 30–32, 39, 46–47, 52, 55, 57, 63 as listed by `grep -n "invite_coach\|invited" supabase/tests/coaches_test.sql`). Keep the "late signup links coach / player" and email-guard sections intact. Replace line 55 with `update coaches set email = 'other@x.ch' where id = :'coach_a';   -- ERROR: Your email cannot be changed here.` and line 57 with `select 'coach row intact' t, email = 'coach@x.ch' as ok from coaches where id = :'coach_a';`.

In `supabase/tests/desk_test.sql` lines 31–32: replace with
```sql
select id as prov from providers limit 1 \gset
select public.add_coach_to_provider(:'prov', 'bruno@x.ch', 'Bruno') as cb \gset
select 'desk added bruno' t, status from provider_coaches where coach_id = :'cb';   -- active
```

In `supabase/tests/flows_test.sql` section 3c (lines 344–364): replace `invite_coach(` by `add_coach_to_provider(:'prov', ` for the desk calls, after adding `select id as prov from providers limit 1 \gset` at the top of 3c; change the expected messages to the ones in part C; delete the Hassan-invites-Dani lines (354–355) and the `Only a coach can invite coaches.` line (364). Line 437: replace `public.invite_coach(text, text)` with `public.add_coach_to_provider(uuid, text, text)`; line 440: `public.add_venue_admin(text)` → `public.add_venue_admin(text, text, text)`.

Run: `for t in coaches_test desk_test flows_test; do echo "== $t"; supabase/tests/fresh.sh $t.sql 2>&1 | grep -v "NOTICE\|WARNING\|HINT" | grep -i " f$\|^f$\|does not exist\|syntax error"; done`
Expected: no output.

- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/0016_providers.sql supabase/tests/
git commit -m "0016 C: desk adds/removes coaches per provider, coaches accept or decline; coach referrals removed"
```

---

### Task 4: Migration part D — places and courts management, opening hours, place-aware court picking

**Files:**
- Modify: `supabase/migrations/0016_providers.sql` (append)
- Modify: `supabase/tests/providers_test.sql` (append section 5)

**Interfaces:**
- Produces: `add_place(p_provider, p_name) returns uuid`, `rename_place(p_place, p_name)`, `set_place_hours(p_place, p_open time, p_close time)`, `add_court(p_place, p_name) returns uuid`, `rename_court(p_court, p_name)`, `remove_court(p_court)`; trigger `guard_place_hours` on `slots` and `rentals`; `fill_slot_court` restricted to the coach's places; `accept_requests(p_ids uuid[], p_court uuid default null, p_place uuid default null)`.

- [ ] **Step 1: Append the failing test (section 5)**

```sql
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
select '5 old out-of-hours rows kept' t, count(*) from rentals where court_id = :'co1';   -- 1
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d3';
insert into rentals (court_id,day,start_time,duration,name) values (:'co1',current_date+6,'21:30',60,'Late');   -- ERROR: JPadel Oerlikon is open 08:00 to 22:00.
select public.remove_court(:'co1');                                                       -- ERROR: That court has 3 upcoming sessions or rentals. Move them first.
select public.remove_court((select id from courts where name = 'Oerlikon 2'));
select '5 empty court removed' t, count(*) from courts where name = 'Oerlikon 2';         -- 0
reset role;
-- an off-day request confirmed with p_place lands on a free court of that place
insert into players (coach_id,name,email) values (:'cb','Rolf','rolf@x.ch') returning id as rolf \gset
insert into auth.users (id,email,email_confirmed_at) values ('00000000-0000-0000-0000-0000000000a2','rolf@x.ch',now());
update players set user_id = '00000000-0000-0000-0000-0000000000a2' where id = :'rolf';
update coaches set off_day_min = 1 where id = :'cb';
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.request_session(:'cb', current_date+8, '11:00') as rq \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select public.accept_requests(array[:'rq'], null, :'place_b3');
select '5 confirmed on the chosen place' t, c.place_id = :'place_b3' as ok from slots s join courts c on c.id = s.court_id where s.request_id = :'rq';
reset role;
```

- [ ] **Step 2: Run it to see it fail**

Run: `supabase/tests/fresh.sh providers_test.sql 2>&1 | grep -c "function public.add_place.*does not exist"`
Expected: ≥ 1.

- [ ] **Step 3: Append part D to the migration**

```sql
-- ---------------------------------------------------------------- D. the desk shapes its places: name, hours, courts
create or replace function public.add_place(p_provider uuid, p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid;
begin
  if not public.is_provider_admin(p_provider) then raise exception 'Only the desk can add places.'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'Enter a name.'; end if;
  insert into places (provider_id, name, position) values (p_provider, trim(p_name), (select coalesce(max(position), 0) + 1 from places where provider_id = p_provider)) returning id into pid;
  return pid;
end $$;
create or replace function public.rename_place(p_place uuid, p_name text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_place not in (select public.my_place_ids()) then raise exception 'Not your place.'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'Enter a name.'; end if;
  update places set name = trim(p_name) where id = p_place;
end $$;
create or replace function public.set_place_hours(p_place uuid, p_open time, p_close time) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_place not in (select public.my_place_ids()) then raise exception 'Not your place.'; end if;
  if p_open is null or p_close is null or p_open >= p_close then raise exception 'Opening time must be before closing time.'; end if;
  update places set open_time = p_open, close_time = p_close where id = p_place;
end $$;
create or replace function public.add_court(p_place uuid, p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if p_place not in (select public.my_place_ids()) then raise exception 'Not your place.'; end if;
  if length(trim(coalesce(p_name, ''))) < 1 then raise exception 'Enter a name.'; end if;
  insert into courts (place_id, name, position) values (p_place, trim(p_name), (select coalesce(max(position), 0) + 1 from courts where place_id = p_place)) returning id into cid;
  return cid;
end $$;
create or replace function public.rename_court(p_court uuid, p_name text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_court not in (select public.desk_court_ids()) then raise exception 'Not your place.'; end if;
  if length(trim(coalesce(p_name, ''))) < 1 then raise exception 'Enter a name.'; end if;
  update courts set name = trim(p_name) where id = p_court;
end $$;
-- a court with upcoming sessions or rentals stays; past ones are kept as history by moving nothing: the FK is restrict
create or replace function public.remove_court(p_court uuid) returns void
language plpgsql security definer set search_path = public as $$
declare n int; tz text;
begin
  if p_court not in (select public.desk_court_ids()) then raise exception 'Not your place.'; end if;
  select pl.timezone into tz from courts c join places pl on pl.id = c.place_id where c.id = p_court;
  select (select count(*) from slots s where s.court_id = p_court and (s.day + s.start_time) >= (now() at time zone tz))
       + (select count(*) from rentals r where r.court_id = p_court and (r.day + r.start_time) >= (now() at time zone tz)) into n;
  if n > 0 then raise exception 'That court has % upcoming sessions or rentals. Move them first.', n; end if;
  if exists (select 1 from slots where court_id = p_court) then raise exception 'That court has past sessions on it and cannot be removed. Rename it instead.'; end if;
  delete from rentals where court_id = p_court;
  delete from courts where id = p_court;
end $$;

-- new sessions and rentals must fit inside the place's opening hours; existing rows are never re-checked
create or replace function public.guard_place_hours() returns trigger
language plpgsql security definer set search_path = public as $$
declare o time; c time; nm text;
begin
  if new.court_id is null then return new; end if;
  select p.open_time, p.close_time, p.name into o, c, nm from courts ct join places p on p.id = ct.place_id where ct.id = new.court_id;
  if new.start_time < o or new.start_time::interval + make_interval(mins => new.duration) > c::interval then
    raise exception '% is open % to %.', nm, to_char(o, 'HH24:MI'), to_char(c, 'HH24:MI');
  end if;
  return new;
end $$;
create trigger guard_place_hours before insert or update of day, start_time, duration, court_id on public.slots
  for each row execute function public.guard_place_hours();
create trigger guard_place_hours before insert or update of day, start_time, duration, court_id on public.rentals
  for each row execute function public.guard_place_hours();

-- a slot saved without a court gets one at the place of the coach's last court, else at any place the coach works at
create or replace function public.fill_slot_court() returns trigger
language plpgsql security definer set search_path = public as $$
declare pick uuid; pl uuid;
begin
  if new.court_id is null then
    select c.place_id, c.id into pl, pick from coaches co join courts c on c.id = co.last_court_id where co.id = new.coach_id;
    if pick is not null and public.court_busy(pick, new.day, new.start_time, new.duration, new.id, null) is not null then pick := null; end if;
    if pick is null then
      select c.id into pick from courts c
        where (pl is not null and c.place_id = pl)
           or (pl is null and c.place_id in (select p.id from places p join provider_coaches pc on pc.provider_id = p.provider_id where pc.coach_id = new.coach_id and pc.status = 'active'))
          and public.court_busy(c.id, new.day, new.start_time, new.duration, new.id, null) is null
        order by c.position, c.name limit 1;
    end if;
    if pick is null then raise exception 'Every court is taken at %.', to_char(new.start_time, 'HH24:MI'); end if;
    new.court_id := pick;
  end if;
  return new;
end $$;

-- confirming an off-day request: a court is given (p_court), or picked at a place (p_place), or picked by fill_slot_court
drop function public.accept_requests(uuid[], uuid);
create or replace function public.accept_requests(p_ids uuid[], p_court uuid default null, p_place uuid default null) returns int
language plpgsql security definer set search_path = public as $$
declare r booking_requests; s slots; sid uuid; n int := 0; c coaches; lost uuid; txt text; rid uuid; court uuid;
begin
  for rid in select id from booking_requests where id = any(p_ids) and status = 'open' loop
    select * into r from booking_requests where id = rid;
    if not public.is_coach(r.coach_id) then raise exception 'Not allowed.'; end if;
    select * into c from coaches where id = r.coach_id;
    if r.slot_id is not null then
      select * into s from slots where id = r.slot_id for update;
      if s.status <> 'open' then raise exception 'That time was already given to someone else.'; end if;
    end if;
    select * into r from booking_requests where id = rid and status = 'open' for update;
    if r.id is null then raise exception 'That request is no longer open.'; end if;
    if r.slot_id is not null then
      update slots set status = 'booked', booked_by = r.player_id, guests = r.guests, request_id = r.id where id = s.id;
      sid := s.id;
    else
      if not exists (select 1 from work_days w where w.coach_id = r.coach_id and w.day = r.day)
         and (select count(*) from booking_requests x where x.coach_id = r.coach_id and x.day = r.day and x.status = 'open') < c.off_day_min then
        raise exception '% needs % requests before you can accept. Add it as a work day to accept anyway.', to_char(r.day, 'Dy DD Mon'), c.off_day_min;
      end if;
      sid := null;
      court := p_court;
      if court is null and p_place is not null then
        select ct.id into court from courts ct where ct.place_id = p_place
          and public.court_busy(ct.id, r.day, r.start_time, c.slot_len, null, null) is null order by ct.position, ct.name limit 1;
        if court is null then raise exception 'Every court at % is taken at %.', (select name from places where id = p_place), to_char(r.start_time, 'HH24:MI'); end if;
      end if;
      insert into slots (coach_id, day, start_time, duration, kind, status, booked_by, guests, request_id, court_id)
        values (r.coach_id, r.day, r.start_time, c.slot_len, 'private', 'booked', r.player_id, r.guests, r.id, court)
        on conflict (coach_id, day, start_time) do nothing
        returning id into sid;
      if sid is null then raise exception 'There is already a slot on % at %. Move or remove it first.', r.day, r.start_time; end if;
      insert into work_days (coach_id, day) values (r.coach_id, r.day) on conflict do nothing;
    end if;
    insert into slot_party (slot_id, player_id, coach_id, status)
      select sid, rp.player_id, r.coach_id, rp.status from request_party rp where rp.request_id = r.id;
    update booking_requests set status = 'accepted' where id = r.id;
    txt := 'Confirmed: ' || public.when_text(r.day, r.start_time) || ' with ' || split_part(c.name, ' ', 1) || '.';
    perform public.notify(r.coach_id, public.request_people(r.id), case when r.kind = 'group' then 'group_confirmed' else 'confirmed' end, txt, 'slot', sid);
    if r.slot_id is not null then
      for lost in select id from booking_requests where slot_id = r.slot_id and status = 'open' and id <> r.id for update loop
        update booking_requests set status = 'declined', decline_reason = 'filled' where id = lost and status = 'open';
        perform public.notify(r.coach_id, array(select x from unnest(public.request_everyone(lost)) x where x <> all (public.request_people(r.id))), 'filled',
          public.when_text(r.day, r.start_time) || ' went to someone else. Pick another time.', 'request', lost);
      end loop;
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------- D. grants, realtime, ticks
revoke execute on function public.add_place(uuid, text), public.rename_place(uuid, text), public.set_place_hours(uuid, time, time),
  public.add_court(uuid, text), public.rename_court(uuid, text), public.remove_court(uuid), public.accept_requests(uuid[], uuid, uuid) from public, anon;
grant execute on function public.add_place(uuid, text), public.rename_place(uuid, text), public.set_place_hours(uuid, time, time),
  public.add_court(uuid, text), public.rename_court(uuid, text), public.remove_court(uuid), public.accept_requests(uuid[], uuid, uuid) to authenticated;
revoke execute on function public.guard_place_hours() from public, anon, authenticated;
do $$
declare t text;
begin
  foreach t in array array['providers','places','provider_coaches','courts'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
create trigger tick_provider_coaches after insert or update or delete on public.provider_coaches for each row execute function public.tick_coach();
```

- [ ] **Step 4: Run the test**

Run: `supabase/tests/fresh.sh providers_test.sql 2>&1 | grep -v NOTICE | sed -n '/^5 /p;/ERROR/p' | tail -16`
Expected `5 …` lines: `Altstetten 1`, `JPadel Oerlikon`, `1`, `0`, `t`; errors in order: `Opening time must be before closing time.`, `Only the desk can add places.`, `Not your place.`, `JPadel Oerlikon is open 08:00 to 22:00.` (three times), `That court has 3 upcoming sessions or rentals. Move them first.`

- [ ] **Step 5: Full regression and commit**

Run: `for t in rls_test admins_test requests_test coaches_test names_test courts_test desk_test moves_test overlap_test flows_test ticks_test; do echo "== $t"; supabase/tests/fresh.sh $t.sql 2>&1 | grep -v "NOTICE\|WARNING\|HINT" | grep -i " f$\|^f$\|does not exist\|syntax error"; done`
Expected: only `Nora F | f` under rls_test. If a suite inserts slots ending after 23:00 (e.g. 22:00 + 90), that is now a real refusal: change the test's time to 21:00 and note the ruling.

```bash
git add supabase/migrations/0016_providers.sql supabase/tests/providers_test.sql supabase/tests/
git commit -m "0016 D: places and courts management, opening hours, place-aware court picking, accept_requests(p_place)"
```

---

### Task 5: Types, store and the selected place

**Files:**
- Modify: `src/lib/types.ts`
- Modify: `src/lib/store.tsx`
- Modify: `src/lib/derive.ts`
- Modify: `src/lib/util.ts`

**Interfaces:**
- Produces: types `Provider`, `Place`, `ProviderCoach`, `Court { id; name; place_id; position }`; `Data.providers`, `Data.places`, `Data.links` (coach's `ProviderCoach[]`), `DeskData.providers`, `DeskData.places`, `DeskData.admin { provider_id; place_id | null }`; context fields `place: Place | null`, `setPlace(id: string)`; helpers `courtsAt(d, placeId)`, `placeOfCourt(d, courtId)`, `timesFor(place)`, `hoursOf(place): [startHour, endHour]`.
- Removes: `InvitedCoach`, `Data.invitedCoaches`, `Coach.invited_by`.

- [ ] **Step 1: Types**

In `src/lib/types.ts`: remove `invited_by: string | null;` from `Coach`; delete `export type InvitedCoach …`; replace `export type Court = { id: string; name: string };` with:

```ts
export type Provider = { id: string; name: string };
export type Place = { id: string; provider_id: string; name: string; timezone: string; open_time: string; close_time: string; position: number };
export type ProviderCoach = { provider_id: string; coach_id: string; status: 'invited' | 'active' };
export type Court = { id: string; name: string; place_id: string; position: number };
```

In `Data`: replace `invitedCoaches: InvitedCoach[]; // coach: coaches this coach invited` with
```ts
  providers: Provider[];      // providers I may see (coach: mine incl. invitations; player: my coach's)
  places: Place[];            // their places
  links: ProviderCoach[];     // coach: my provider links (status invited = pending invitation); player: []
```
In `DeskData`: add after `me`:
```ts
  admin: { provider_id: string; place_id: string | null };   // my admin row: tied to one place or the whole provider
  providers: Provider[];
  places: Place[];            // the places I administer
```

- [ ] **Step 2: Store loads them and holds the selected place**

In `src/lib/store.tsx`:
- Import `Place`, `Provider`, `ProviderCoach` instead of `InvitedCoach`.
- In `loadData`, replace the `invitedCoaches` entry in the `Promise.all` with three entries (keep the destructuring order in sync):
```ts
    maybe<Provider[]>(supabase.from('providers').select('id,name').order('name'), []),
    maybe<Place[]>(supabase.from('places').select('*').order('position').order('name'), []),
    role === 'coach' ? maybe<ProviderCoach[]>(supabase.from('provider_coaches').select('provider_id,coach_id,status').eq('coach_id', cid), []) : Promise.resolve([] as ProviderCoach[]),
```
  and the courts line becomes `maybe<Data['courts']>(supabase.from('courts').select('id,name,place_id,position').order('position').order('name'), [])`. Return `providers, places, links` in place of `invitedCoaches`.
- In `loadDesk`, add to the `Promise.all`:
```ts
    must<{ provider_id: string; place_id: string | null }[]>(supabase.from('venue_admins').select('provider_id,place_id').eq('user_id', uid)),
    must<Provider[]>(supabase.from('providers').select('id,name').order('name')),
    must<Place[]>(supabase.from('places').select('*').order('position').order('name')),
```
  courts select becomes `'id,name,place_id,position'` ordered by position then name. Return `admin: admins[0], providers, places`. Remove `void uid;`.
- Context: add `place: Place | null; setPlace: (id: string) => void;` to `Ctx`. In `DataProvider`:
```ts
  const PLACE_KEY = 'bandeja-place';
  const [placeId, setPlaceId] = useState<string | null>(() => { try { return localStorage.getItem(PLACE_KEY); } catch { return null; } });
  const place = useMemo(() => d.places.find((p) => p.id === placeId) || d.places[0] || null, [d.places, placeId]);
  const setPlace = useCallback((id: string) => { setPlaceId(id); try { localStorage.setItem(PLACE_KEY, id); } catch { /* ignore */ } }, []);
```
  (`d.places` arrives ordered by position then name; for a coach the first place of the first provider is the default, which matches the spec once Task 6 sorts places by provider.) Pass `place, setPlace` into the provider value.

- [ ] **Step 3: Helpers**

In `src/lib/derive.ts`, after `courtName`:
```ts
export const courtsAt = (d: { courts: Court[] }, placeId: string | null) => (placeId ? d.courts.filter((c) => c.place_id === placeId) : d.courts);
export const placeOfCourt = (d: { courts: Court[]; places: Place[] }, courtId: string | null) => { const c = d.courts.find((x) => x.id === courtId); return c ? d.places.find((p) => p.id === c.place_id) : undefined; };
```
(import `Court`, `Place` from `./types`). Change `anyCourtFree` to take a place: `export const anyCourtFree = (d: Data, day: string, time: string, len: number, placeId?: string | null) => courtsAt(d, placeId ?? null).some((c) => courtFree(d, c.id, day, time, len));`.

In `src/lib/util.ts`, after `TIMES`:
```ts
// start times inside a place's opening hours, for a session of `len` minutes
export const timesFor = (p: { open_time: string; close_time: string } | null, len = 60) =>
  p ? TIMES.filter((t) => t >= p.open_time.slice(0, 5) && toMin(t) + len <= toMin(p.close_time.slice(0, 5))) : TIMES;
// whole hours a timetable should draw, [first, last)
export const hoursOf = (p: { open_time: string; close_time: string } | null): [number, number] =>
  p ? [Math.floor(toMin(p.open_time) / 60), Math.ceil(toMin(p.close_time) / 60)] : [6, 23];
```
`toMin` is declared later in the file as a `const`; move the `TIMES` block below `toMin` or declare `timesFor`/`hoursOf` after line 42.

- [ ] **Step 4: Build**

Run: `npm run build 2>&1 | grep -E "error|✓ built"`
Expected: errors only in `Settings.tsx` (`invitedCoaches`), `DeskApp.tsx` (`invited_by`), and callers of `anyCourtFree` if any pass the wrong arity. Those are fixed in Tasks 6–8; do not commit until the build is green, so fold the minimal fixes in: delete the `CoachesPanel` function and its `<CoachesPanel />` usage from `Settings.tsx` (Task 6 adds its replacement), and remove the `invited_by` fragment from `DeskApp.tsx`.

Run again. Expected: `✓ built`.

- [ ] **Step 5: Commit**

```bash
git add src/lib src/coach/Settings.tsx src/desk/DeskApp.tsx
git commit -m "Types and store: providers, places, provider links, selected place; referral panel removed"
```

---

### Task 6: Coach side — provider and place controls, invitations, place-aware pickers

**Files:**
- Modify: `src/ui/kit.tsx` (add `PickTitle`)
- Modify: `src/styles.css`
- Modify: `src/coach/Calendar.tsx`
- Modify: `src/ui/CourtsSheet.tsx`
- Modify: `src/coach/Settings.tsx`

**Interfaces:**
- Consumes: `place`, `setPlace`, `d.providers`, `d.places`, `d.links`, `courtsAt`, `timesFor`, `hoursOf` from Task 5.
- Produces: `PickTitle({ options, value, onChange, as, label })` in `kit.tsx`, reused by Task 7.

- [ ] **Step 1: `PickTitle`**

Append to `src/ui/kit.tsx`:
```tsx
// A heading that is also a picker: with one option it is plain text; with more it shows a chevron and opens a sheet.
export function PickTitle({ options, value, onChange, as = 'h2', label }: {
  options: { id: string; name: string; detail?: string }[]; value: string | null; onChange: (id: string) => void; as?: 'h2' | 'eyebrow'; label: string;
}) {
  const [open, setOpen] = useState(false);
  const cur = options.find((o) => o.id === value) || options[0];
  if (!cur) return null;
  const text = cur.name;
  if (options.length < 2) return as === 'h2' ? <h2 className="h2">{text}</h2> : <span className="eyebrow">{text}</span>;
  return (
    <>
      <button type="button" className={'ptitle ' + as} aria-haspopup="dialog" aria-label={`${label}: ${text}. Change`} onClick={() => setOpen(true)}>{text} <span aria-hidden="true">⌄</span></button>
      {open && (
        <Sheet onClose={() => setOpen(false)} labelledBy="pt-h">
          <SheetHead id="pt-h" title={label} onClose={() => setOpen(false)} />
          <div className="plist">{options.map((o) => (
            <button key={o.id} type="button" aria-pressed={o.id === cur.id} onClick={() => { onChange(o.id); setOpen(false); }}>
              <b>{o.name}</b>{o.detail && <span className="muted">{o.detail}</span>}
            </button>
          ))}</div>
        </Sheet>
      )}
    </>
  );
}
```
Append to `src/styles.css` (before the `/* intro */` section):
```css
/* pick title: a heading or eyebrow that opens a sheet of choices */
.ptitle{border:0;background:none;padding:0;text-align:left;color:var(--fg);display:inline-flex;align-items:center;gap:6px}
.ptitle.h2{font-size:30px;font-weight:750}
.ptitle.eyebrow{font-size:12px;letter-spacing:.08em;text-transform:uppercase;font-weight:650;color:var(--muted)}
.ptitle:hover{color:var(--accent)}
.plist{display:flex;flex-direction:column;gap:6px}
.plist button{display:flex;flex-direction:column;align-items:flex-start;gap:2px;border:1px solid var(--line);background:var(--surface);border-radius:var(--r);padding:12px 14px;text-align:left}
.plist button[aria-pressed="true"]{border-color:var(--fg)}
.plist button .muted{font-size:13px}
.slot .pl{margin-left:5px;font-size:10.5px;color:var(--muted)}
```

- [ ] **Step 2: Calendar heading, provider control, invitation banner, place tags**

In `src/coach/Calendar.tsx`:
- Import `PickTitle` from `'../ui/kit'`, `courtsAt`, `placeOfCourt` from derive, `timesFor` from util, and `useMemo` from react.
- In `CoachCalendar`, get `place, setPlace` from `useApp()`, then:
```tsx
  const active = d.links.filter((l) => l.status === 'active').map((l) => l.provider_id);
  const invites = d.links.filter((l) => l.status === 'invited');
  const providers = d.providers.filter((p) => active.includes(p.id));
  const providerId = place ? place.provider_id : providers[0]?.id || null;
  const placesHere = d.places.filter((p) => p.provider_id === providerId);
  const multiPlace = d.places.filter((p) => active.includes(p.provider_id)).length > 1;
  const sessionsToday = (pid: string) => d.slots.filter((s) => s.day === today && placeOfCourt(d, s.court_id)?.id === pid).length;
  const pickProvider = (pid: string) => { const first = d.places.find((p) => p.provider_id === pid); if (first) setPlace(first.id); };
```
  Replace `<div><h2 className="h2">Calendar</h2><p className="muted sub">…</p></div>` with:
```tsx
        <div>
          {providers.length > 1 && <PickTitle as="eyebrow" label="Provider" options={providers.map((p) => ({ id: p.id, name: p.name, detail: `${d.places.filter((x) => x.provider_id === p.id).length} place${d.places.filter((x) => x.provider_id === p.id).length === 1 ? '' : 's'}` }))} value={providerId} onChange={pickProvider} />}
          {placesHere.length > 1
            ? <PickTitle label="Place" options={placesHere.map((p) => ({ id: p.id, name: p.name, detail: `${courtsAt(d, p.id).length} court${courtsAt(d, p.id).length === 1 ? '' : 's'} · ${sessionsToday(p.id)} session${sessionsToday(p.id) === 1 ? '' : 's'} today` }))} value={place?.id || null} onChange={setPlace} />
            : <h2 className="h2">{placesHere.length === 1 && providers.length > 1 ? placesHere[0].name : 'Calendar'}</h2>}
          <p className="muted sub">Every week is different: tap a day's label to add it as a work day or remove it. Adding a slot also marks the day.</p>
        </div>
```
- After `{d.moves.map(...)}` add `{invites.map((l) => <ProviderInviteBanner key={l.provider_id} providerId={l.provider_id} />)}` and define:
```tsx
// Another provider added this coach. Nothing changes until they accept.
function ProviderInviteBanner({ providerId }: { providerId: string }) {
  const { d, run } = useApp();
  const name = d.providers.find((p) => p.id === providerId)?.name || 'A padel provider';
  const [busy, setBusy] = useState(false);
  const answer = async (ok: boolean) => { if (busy) return; setBusy(true); await run(() => supabase.rpc(ok ? 'accept_provider' : 'decline_provider', { p_provider: providerId }), ok ? `You now coach at ${name}.` : 'Declined'); setBusy(false); };
  return (
    <div className="banner"><span className="pulse" aria-hidden="true" />
      <div className="b-body"><b>{name} added you as a coach</b><div className="muted" style={{ fontSize: 13.5 }}>Accept to see their places and courts and plan sessions there.</div></div>
      <button className="btn" disabled={busy} onClick={() => answer(false)}>Decline</button>
      <button className="btn primary" disabled={busy} onClick={() => answer(true)}>Accept</button>
    </div>
  );
}
```
- In `DayCol`, the slot label: after the `.ct` court span add `{multi && <span className="pl">{placeOfCourt(d, s.court_id)?.name}</span>}` where `const multi = d.places.filter((p) => d.links.some((l) => l.status === 'active' && l.provider_id === p.provider_id)).length > 1;` is computed at the top of `DayCol`.
- `DayCol`'s `confirmOn` becomes `run(() => supabase.rpc('accept_requests', { p_ids: ids, p_court: cid }), …)` (unchanged) and `CourtSheet` filters: `courtsAt(d, place?.id || null)` instead of `d.courts`, with `const { d, place } = useApp();`. Add under the list: `{place && <p className="muted" style={{ fontSize: 13 }}>At {place.name}. Change the place from the calendar heading.</p>}`.

- [ ] **Step 3: Add slot at the selected place, within its hours**

In `AddSlot`: `const { d, run, place } = useApp();` then
```tsx
  const courts = courtsAt(d, place?.id || null);
  const times = timesFor(place, Number(len));
  const [time, setTime] = useState(times.find((t) => t >= '17:00' && !taken.includes(t)) || times[0] || '17:00');
  const [court, setCourt] = useState(() => {
    const free = (id: string) => courtFree(d, id, day, time, d.coach.slot_len);
    const last = d.coach.last_court_id && courts.some((c) => c.id === d.coach.last_court_id) ? d.coach.last_court_id : null;
    return (last && free(last) ? last : courts.find((c) => free(c.id))?.id) || last || courts[0]?.id || '';
  });
```
Replace `TIMES.map` with `times.map`, `d.courts.map` with `courts.map`, and `anyCourtFree(d, day, time, Number(len))` with `anyCourtFree(d, day, time, Number(len), place?.id)`. When `len` changes and `time` is no longer in `times`, reset it: `onChange={(e) => { setLen(e.target.value); const tt = timesFor(place, Number(e.target.value)); if (!tt.includes(time)) setTime(tt[tt.length - 1] || time); }}`. Remove the now-unused `TIMES` import if nothing else uses it.

- [ ] **Step 4: Courts timetable follows the place and its hours**

In `src/ui/CourtsSheet.tsx`: `const { d, today, reload, place } = useApp();`, replace the constants with `const [START, END] = hoursOf(place); const RH = 22;` inside the component (import `hoursOf`), `const courts = courtsAt(d, place?.id || null)` and use `courts` for `n`, the header cells and the columns. Eyebrow: `eyebrow={place ? place.name : 'Courts'}`.

- [ ] **Step 5: Settings: "Where you coach"**

In `src/coach/Settings.tsx`, where `<CoachesPanel />` was, add `<WherePanel />`:
```tsx
// The providers this coach works for, and their places. Adding and removing is done by each provider's desk.
function WherePanel() {
  const { d } = useApp();
  const active = d.links.filter((l) => l.status === 'active').map((l) => l.provider_id);
  const providers = d.providers.filter((p) => active.includes(p.id));
  return (
    <div className="panel"><h3>Where you coach</h3>
      {providers.map((p) => (
        <div className="optrow" key={p.id}><div className="grow"><b>{p.name}</b>
          <div className="muted" style={{ fontSize: 13 }}>{d.places.filter((x) => x.provider_id === p.id).map((x) => x.name).join(' · ') || 'No places yet'}</div></div></div>
      ))}
      {!providers.length && <p className="empty">No provider yet. The desk of a padel provider adds you with your email.</p>}
      <p className="muted" style={{ margin: '8px 0 0', fontSize: 13 }}>A provider's desk adds and removes coaches. Ask them if something is missing.</p>
    </div>
  );
}
```
Remove the now-unused `InviteSheet, coachInviteText` import if `Settings.tsx` no longer uses them.

- [ ] **Step 6: Build and look**

Run: `npm run build 2>&1 | grep -E "error|✓ built"` → `✓ built`.
Then `npm run dev` against the local stack is optional; at minimum confirm in the dev server with the production `.env` **read-only**: the calendar heading reads "Calendar" (one provider, one place) and nothing else moved. Do not write anything.

- [ ] **Step 7: Commit**

```bash
git add src/ui/kit.tsx src/styles.css src/coach/Calendar.tsx src/ui/CourtsSheet.tsx src/coach/Settings.tsx
git commit -m "Coach: provider and place controls, provider invitations, slots and courts follow the selected place and its hours"
```

---

### Task 7: Desk side — Places page, place picker on Courts, add/remove coaches

**Files:**
- Modify: `src/desk/DeskApp.tsx`
- Modify: `src/desk/Courts.tsx`
- Create: `src/desk/Places.tsx`

**Interfaces:**
- Consumes: `PickTitle`, `place/setPlace`, `d.admin`, `d.places`, `courtsAt`, `timesFor`, `hoursOf`; RPCs from Tasks 3–4.

- [ ] **Step 1: Places page**

`src/desk/Places.tsx`:
```tsx
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { useDesk } from '../lib/store';
import { courtsAt } from '../lib/derive';
import { TIMES } from '../lib/util';
import type { Place } from '../lib/types';

// Each place of the provider: its name, opening hours and courts. A place-tied admin sees only their place.
export function PlacesPage() {
  const { d, run } = useDesk();
  const [name, setName] = useState(''); const [busy, setBusy] = useState(false);
  const wide = d.admin.place_id === null;
  const add = async () => {
    const n = name.trim(); if (busy || n.length < 2) return;
    setBusy(true); if (await run(() => supabase.rpc('add_place', { p_provider: d.admin.provider_id, p_name: n }), `${n} added`)) setName(''); setBusy(false);
  };
  return (
    <div className="stack-v"><div className="head-row"><div><h2 className="h2">Places</h2><p className="muted sub">{d.providers[0]?.name}</p></div></div>
      {d.places.map((p) => <PlaceCard key={p.id} p={p} />)}
      {wide && <div className="panel"><h3>Add a place</h3>
        <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
          <input type="text" style={{ flex: '1 1 200px', width: 'auto' }} placeholder="Name, e.g. Oerlikon" aria-label="Place name" value={name} onChange={(e) => setName(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') add(); }} />
          <button className="btn primary" onClick={add} disabled={busy || name.trim().length < 2}>Add</button>
        </div></div>}
    </div>
  );
}

function PlaceCard({ p }: { p: Place }) {
  const { d, run } = useDesk();
  const courts = courtsAt(d, p.id);
  const [court, setCourt] = useState(''); const [busy, setBusy] = useState(false);
  const hours = TIMES.concat('23:00');
  const setHours = (o: string, c: string) => run(() => supabase.rpc('set_place_hours', { p_place: p.id, p_open: o, p_close: c }), 'Hours saved');
  const rename = async () => { const n = window.prompt('Place name', p.name); if (n && n.trim() !== p.name) await run(() => supabase.rpc('rename_place', { p_place: p.id, p_name: n }), 'Renamed'); };
  const renameCourt = async (id: string, cur: string) => { const n = window.prompt('Court name', cur); if (n && n.trim() !== cur) await run(() => supabase.rpc('rename_court', { p_court: id, p_name: n }), 'Renamed'); };
  const removeCourt = (id: string, nm: string) => { if (window.confirm(`Remove ${nm}? Only possible when nothing is planned on it.`)) run(() => supabase.rpc('remove_court', { p_court: id }), `${nm} removed`); };
  const addCourt = async () => {
    const n = court.trim() || `Court ${courts.length + 1}`; if (busy) return;
    setBusy(true); if (await run(() => supabase.rpc('add_court', { p_place: p.id, p_name: n }), `${n} added`)) setCourt(''); setBusy(false);
  };
  return (
    <div className="panel">
      <h3>{p.name} <button className="btn sm" onClick={rename}>Rename</button></h3>
      <div className="row2">
        <div className="field"><label htmlFor={'op-' + p.id}>Opens</label><select id={'op-' + p.id} value={p.open_time.slice(0, 5)} onChange={(e) => setHours(e.target.value, p.close_time.slice(0, 5))}>{hours.map((t) => <option key={t}>{t}</option>)}</select></div>
        <div className="field"><label htmlFor={'cl-' + p.id}>Closes</label><select id={'cl-' + p.id} value={p.close_time.slice(0, 5)} onChange={(e) => setHours(p.open_time.slice(0, 5), e.target.value)}>{hours.map((t) => <option key={t}>{t}</option>)}</select></div>
      </div>
      <p className="muted" style={{ margin: '0 0 8px', fontSize: 13 }}>Same hours every day. New sessions and rentals must fit inside them.</p>
      <div className="eyebrow">Courts · {courts.length}</div>
      {courts.map((c) => (
        <div className="optrow" key={c.id}><div className="grow"><b>{c.name}</b></div>
          <button className="btn sm" onClick={() => renameCourt(c.id, c.name)}>Rename</button>
          <button className="btn sm" onClick={() => removeCourt(c.id, c.name)}>Remove</button></div>
      ))}
      <div style={{ display: 'flex', gap: 8, marginTop: 8 }}>
        <input type="text" style={{ flex: 1, width: 'auto' }} placeholder={`Court ${courts.length + 1}`} aria-label="New court name" value={court} onChange={(e) => setCourt(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') addCourt(); }} />
        <button className="btn" onClick={addCourt} disabled={busy}>Add court</button>
      </div>
    </div>
  );
}
```
(`window.prompt`/`confirm` are acceptable here: the desk is a laptop-first screen and these are rare admin actions. If the project prefers sheets, replace them with a small `Sheet` with one input; keep the copy.)

- [ ] **Step 2: Wire the page and update Coaches**

In `src/desk/DeskApp.tsx`:
- Import `PlacesPage` and add nav `{ to: '/places', label: 'Places', icon: 'home' }` after Coaches, and `<Route path="/places" element={<PlacesPage />} />`.
- `CoachesPage`: rename heading `Invite a coach` → `Add a coach`, button `Invite` → `Add`, helper text `They sign up with this email and get their own calendar and players. A coach who already uses Bandeja gets an invitation to accept.`; the call becomes `supabase.rpc('add_coach_to_provider', { p_provider: d.admin.provider_id, p_email: em, p_name: n })`. Hide the whole panel when `d.admin.place_id !== null`. The `InviteSheet` only makes sense for a brand-new coach: show it when the returned id is not already in `d.coaches` before the reload (capture `const was = d.coaches.some((c) => c.email === em)` before calling `run`; show the sheet only if `!was`).
- Each coach row: remove the `invited_by` text; add after the sign-up state: `{d.admin.place_id === null && <button className="btn sm" style={{ marginLeft: 8 }} onClick={() => setRemoving(c)}>Remove</button>}`; render `{removing && <RemoveCoachSheet c={removing} onClose={() => setRemoving(null)} />}`:
```tsx
function RemoveCoachSheet({ c, onClose }: { c: Coach; onClose: () => void }) {
  const { d, run, today } = useDesk();
  const n = d.slots.filter((s) => s.coach_id === c.id && s.day >= today).length;
  const [busy, setBusy] = useState(false);
  const go = async () => { if (busy) return; setBusy(true); const ok = await run(() => supabase.rpc('remove_coach_from_provider', { p_provider: d.admin.provider_id, p_coach: c.id }), `${first(c.name)} removed`); setBusy(false); if (ok) onClose(); };
  return (
    <Sheet onClose={onClose} labelledBy="rc-h">
      <SheetHead id="rc-h" eyebrow="Remove coach" title={c.name} onClose={onClose} />
      <p className="muted" style={{ margin: 0 }}>{n ? `${n} upcoming session${n === 1 ? '' : 's'} on your courts will be cancelled and the players told.` : 'Nothing is planned on your courts.'} Their players and reviews stay with them.</p>
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={busy} onClick={go}>Remove</button></div></div>
    </Sheet>
  );
}
```
  (import `Coach` type, `Sheet`, `SheetHead`.) Note `d.slots` on the desk already contains only this admin's places (policy), so `n` is "on your courts".
- `CoachPlan`: no code change needed; the desk's `d.slots` is already place-scoped. Change the label to `… in the next 7 days at your place${d.places.length > 1 ? 's' : ''}`.

- [ ] **Step 3: Courts page picker and hours**

In `src/desk/Courts.tsx`:
- `const { d, today, place, setPlace } = useDesk();` Replace the constants with `const [START, END] = hoursOf(place); const RH = 28;` inside `CourtsPage` (keep `top`/`mins` helpers but make `top` a closure using `START`). `LAST` becomes `timesFor(place, 30).slice(-1)[0] || '22:00'`.
- `const courts = courtsAt(d, place?.id || null); const n = courts.length;` and filter `slots`/`rentals` to those courts' ids.
- Heading: replace `<h2 className="h2">Courts</h2>` with `<PickTitle label="Place" options={d.places.map((p) => ({ id: p.id, name: p.name, detail: `${courtsAt(d, p.id).length} courts · open ${p.open_time.slice(0, 5)}–${p.close_time.slice(0, 5)}` }))} value={place?.id || null} onChange={setPlace} />` (with one place it renders a plain heading, so the title becomes the place name; that is intended).
- `RentalSheet` and `SessionSheet`: court `<select>`s list `courtsAt(d, place?.id || null)`; start-time `<select>`s use `timesFor(place, Number(len))` (rental) and `timesFor(place, s.duration)` (move).

- [ ] **Step 4: Build and commit**

Run: `npm run build 2>&1 | grep -E "error|✓ built"` → `✓ built`.

```bash
git add src/desk
git commit -m "Desk: Places page (name, hours, courts), place picker on Courts, add and remove coaches per provider"
```

---

### Task 8: Player side, docs, final checks and PR

**Files:**
- Modify: `src/player/Book.tsx`
- Modify: `README.md`, `.claude/status.md`
- Modify: `src/intro/copy.ts` only if a sentence became false (check: the desk card and slide 6 are still true; expected: no change)

- [ ] **Step 1: Place name on the player's sessions**

In `src/player/Book.tsx`: `const multi = d.places.length > 1;` in `BookPage`; in the upcoming-session row, after `courtName(d, s.court_id)` append `${multi && placeOfCourt(d, s.court_id) ? ', ' + placeOfCourt(d, s.court_id)!.name : ''}` (import `placeOfCourt`). In the offered-slots list (the `slotLabel`/court text for `s.status === 'open'` rows), append the same. `RequestForm`'s `anyCourtFree(d, day, t, d.coach.slot_len)` stays place-less (any court of the coach's places); add the helper text `only times with a free court at your coach's places` if the coach has more than one place: `<span className="help">{multi ? "only times with a free court at your coach's places" : 'only times with a free court'}</span>`.

- [ ] **Step 2: README and status**

README: in the desk paragraph (line 31) replace "invites coaches" with "adds coaches to its provider and shapes its places (name, opening hours, courts)"; add to the migration list:
`- \`supabase/migrations/0016_providers.sql\` — providers and places: \`providers\`, \`places\` (opening hours), \`provider_coaches\`; courts belong to a place, desk admins to a provider (optionally one place: \`add_venue_admin(email, provider, place)\`); desk-only \`add_coach_to_provider\`, \`remove_coach_from_provider\`, \`add_place\`, \`set_place_hours\`, \`add_court\`, \`remove_court\`; coaches \`accept_provider\` / \`decline_provider\`; \`accept_requests(p_ids, p_court, p_place)\`; coach referrals removed.`
Add `providers_test.sql` to the test list sentence. Update the SQL-editor instructions: `select public.add_venue_admin('desk@email.com', 'JPadel');`.

`.claude/status.md`: Standing: providers/places on branch `providers`, PR open, 0016 not pushed. Next: Amin reviews, pushes 0016 with `supabase db push --linked --yes -p …`, renames the default provider/place in the Places page. Blocked: nothing.

- [ ] **Step 3: Full verification**

```bash
npm run build 2>&1 | grep -E "error|✓ built"
for t in rls_test admins_test requests_test coaches_test names_test courts_test desk_test moves_test overlap_test flows_test ticks_test providers_test; do echo "== $t"; supabase/tests/fresh.sh $t.sql 2>&1 | grep -v "NOTICE\|WARNING\|HINT" | grep -i " f$\|^f$\|does not exist\|syntax error"; done
```
Expected: `✓ built`; only `Nora F | f` under rls_test.

- [ ] **Step 4: Commit, push the branch, open the PR**

```bash
git add -A
git commit -m "Player: place name on sessions; README and status for providers and places"
git push -u origin providers
gh pr create --title "Providers and places: desk adds coaches, coaches pick the place, opening hours per place" --body "$(cat <<'EOF'
## What
- A provider (e.g. JPadel) owns places; each place has courts, opening hours and its own calendar (spec: docs/superpowers/specs/2026-10-30-providers-places-design.md).
- Desk: Places page (name, hours, courts), place picker on Courts, Add a coach / Remove per provider. Admins can be tied to one place.
- Coach: provider control and place heading (hidden with one choice), invitations from other providers, Add slot and Courts follow the selected place and its hours.
- Coach referrals removed.
- Migration 0016 (not yet pushed to production). Tests: supabase/tests/providers_test.sql, all suites green.

## After merging
`supabase db push --linked --yes -p '…'`, then rename the default provider/place ("Bandeja") from the desk Places page.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
EOF
)"
```

---

## Self-review notes

- Spec coverage: desk adds/removes coaches (T3), invitation accept/decline (T3, T6), Places page with hours and courts (T4, T7), place picker on Courts (T7), place-tied admins (T1, T2, T7), coach two-step picker (T6), calendar place tags (T6), Add slot courts/hours at the selected place (T6), Courts timetable per place (T6, T7), off-day request court at the selected place (T4 + T6 `CourtSheet`; the coach still taps a court, now filtered to the place), player place name (T8), realtime for new tables (T4), ticks on `provider_coaches` (T4), referral removal (T3, T5, T6), migration of live data into "Bandeja" (T1), tests (T1–T4).
- Deliberate deviation from the spec, to ledger as a ruling: the admin table keeps the name `venue_admins` (Task 1 Step 6 edits the spec).
- `accept_requests` with `p_place` is implemented (T4) but the coach UI keeps the "Which court?" sheet filtered to the selected place (T6), which is the tap-to-pick convention; `p_place` serves the player-side round later.
