# Coach Referrals Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An existing coach adds another coach by email; the new coach signs up and gets their own separate coach workspace.

**Architecture:** One migration adds `coaches.invited_by`, an `invite_coach` SECURITY DEFINER function, a `guard_player_email` trigger enforcing one role per email, and an `invited_coaches` view. The app loads the view in coach mode and adds a Coaches panel to Settings that reuses the player invite sheet.

**Tech Stack:** Postgres/Supabase SQL, React + TypeScript (Vite).

**Spec:** docs/superpowers/specs/2026-10-27-coach-referrals-design.md

## Global Constraints
- Never grant anything to `anon`. New table/view → grant to `authenticated`; new app function → `grant execute ... to authenticated`.
- Error messages verbatim from the spec: "That email is already a coach." / "That email belongs to a player. One email is either a coach or a player." / "That email belongs to a coach." / "That player already has a coach."
- Tests run on a local `postgres:16` Docker container: stubs, migrations 0001–0004 in order, then the test file. Trailing `--` comments after `\gset` break psql variables.
- `npm run build` must pass before commit.

## Review Focus
1. Email with capitals/spaces ("  Bob@X.ch ") must normalise and still be refused as a duplicate. (Task 1 test.)
2. A coach admin (not owner) calling `invite_coach` must work and record the owned/administered coach as referrer. (Task 1 test.)
3. The invited coach's auth user already exists and is confirmed → row links immediately; "Signed up" shows. (Task 1 test.)
4. Coach B must not see coach A's slots/players/groups and vice versa. (Task 1 test.)
5. Updating a player's email to a coach's email must be refused too (trigger on update). (Task 1 test.)

---

### Task 1: Migration 0004 and SQL test

**Files:**
- Create: `supabase/migrations/0004_coach_referrals.sql`
- Create: `supabase/tests/coaches_test.sql`

**Interfaces:**
- Produces: `public.invite_coach(p_email text, p_name text) returns uuid` (grant authenticated); view `public.invited_coaches(id, name, email, user_id, invited_by)`.

- [ ] **Step 1: Write the failing test** `supabase/tests/coaches_test.sql`:

```sql
-- Behaviour test for coach referrals. Run after stubs + 0001..0004 (fresh database).
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000c','coach@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000b2','bob@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000e5','admin@x.ch',now());
select public.create_coach('coach@x.ch','Hassan') as coach_a \gset
select public.add_coach_admin('coach@x.ch','admin@x.ch');
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into players (coach_id,name,email,level) values (:'coach_a','Lena H','lena@x.ch',3.2);
insert into slots (coach_id,day,start_time,duration,status) values (:'coach_a',current_date+7,'18:00',60,'open');
-- 1. invite Bob (email with capitals and spaces)
select public.invite_coach('  Bob@X.ch ','Bob B') as coach_b \gset
select '1 bob invited by A' t, invited_by = :'coach_a' and email = 'bob@x.ch' as ok from invited_coaches where id = :'coach_b';  -- true
select '1 bob linked (confirmed user)' t, user_id is not null as ok from invited_coaches where id = :'coach_b';                 -- true
reset role;
select '1 bob has seeded skills' t, count(*) > 0 as ok from test_skills where coach_id = :'coach_b';                           -- true
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
-- 2. duplicates
select public.invite_coach('bob@x.ch','Bob again');            -- ERROR: That email is already a coach.
select public.invite_coach('lena@x.ch','Lena');                -- ERROR: That email belongs to a player. One email is either a coach or a player.
-- 5. A adds a player with Bob's email / updates Lena to Bob's email
insert into players (coach_id,name,email) values (:'coach_a','Bobby','bob@x.ch');   -- ERROR: That email belongs to a coach.
update players set email = 'bob@x.ch' where email = 'lena@x.ch';                    -- ERROR: That email belongs to a coach.
select '5 lena unchanged' t, count(*) from players where email = 'lena@x.ch';       -- 1
reset role;
-- admin of A can invite too, referrer is A
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000e5';
select public.invite_coach('carl@x.ch','Carl C') as coach_c \gset
select 'admin invite referrer is A' t, invited_by = :'coach_a' as ok from invited_coaches where id = :'coach_c';             -- true
select 'A lists two invited' t, count(*) from invited_coaches;                                                              -- 2
reset role;
-- 4/6. Bob acts as coach: separate workspace
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select '6 bob my_coach_ids' t, count(*) from public.my_coach_ids();     -- 1
select '6 bob sees A players' t, count(*) from players;                  -- 0
select '6 bob sees A slots' t, count(*) from slots;                      -- 0
select '6 bob invited list' t, count(*) from invited_coaches;            -- 0
insert into players (coach_id,name,email) values (:'coach_b','Lena again','lena@x.ch');   -- ERROR: That player already has a coach.
insert into players (coach_id,name,email) values (:'coach_b','Nora F','nora@x.ch');       -- ok
select '6 bob own player' t, count(*) from players;                      -- 1
reset role;
-- a player cannot invite coaches
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.invite_coach('dan@x.ch','Dan');                            -- ERROR: Only a coach can invite coaches.
select 'lena sees invited' t, count(*) from invited_coaches;             -- 0
reset role;
```

- [ ] **Step 2: Run it to verify it fails** (fresh DB, stubs + 0001..0003 then the test).
Run: `supabase/tests/fresh.sh coaches_test.sql` (see Step 4 for the helper) — Expected: `function public.invite_coach(unknown, unknown) does not exist`.

- [ ] **Step 3: Write the migration** `supabase/migrations/0004_coach_referrals.sql`:

```sql
-- 0004: coach referrals. A coach invites another coach by email; one email is either a coach or a player.
alter table public.coaches add column invited_by uuid references public.coaches(id) on delete set null;

-- A player's email may not be a coach, and a player belongs to one coach only.
create or replace function public.guard_player_email() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.email := lower(trim(new.email));
  if exists (select 1 from coaches where email = new.email) then
    raise exception 'That email belongs to a coach.';
  end if;
  if exists (select 1 from players where email = new.email and coach_id <> new.coach_id and id <> new.id) then
    raise exception 'That player already has a coach.';
  end if;
  return new;
end $$;
create trigger guard_player_email before insert or update of email on public.players
  for each row execute function public.guard_player_email();

create or replace function public.invite_coach(p_email text, p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare em text; referrer uuid; cid uuid; uid uuid;
begin
  select id into referrer from public.my_coach_ids() id limit 1;
  if referrer is null then raise exception 'Only a coach can invite coaches.'; end if;
  em := lower(trim(coalesce(p_email, '')));
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email.'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'Enter their name.'; end if;
  if exists (select 1 from coaches where email = em) then raise exception 'That email is already a coach.'; end if;
  if exists (select 1 from players where email = em) then
    raise exception 'That email belongs to a player. One email is either a coach or a player.';
  end if;
  select id into uid from auth.users where lower(email) = em and email_confirmed_at is not null;
  insert into coaches (email, name, user_id, invited_by) values (em, trim(p_name), uid, referrer) returning id into cid;
  perform public.seed_coach_defaults(cid);
  return cid;
end $$;

-- Coaches I invited: name and sign-up state only.
create view public.invited_coaches with (security_invoker = false) as
  select id, name, email, user_id, invited_by, created_at from public.coaches
  where invited_by in (select public.my_coach_ids());

revoke all on public.invited_coaches from anon;
grant select on public.invited_coaches to authenticated;
revoke execute on function public.invite_coach(text, text) from public, anon;
grant execute on function public.invite_coach(text, text) to authenticated;
revoke execute on function public.guard_player_email() from public, anon, authenticated;
```
Note: the view is owner-defined (security definer semantics) on purpose: `coaches` RLS only lets a coach read their own row, so the view must bypass it; the `where` clause on `my_coach_ids()` is the access control.

- [ ] **Step 4: Add the helper** `supabase/tests/fresh.sh` (if missing) that recreates a `bandeja_test` database in the running `postgres:16` container, applies `supabase_stubs.sql` and every migration in order, then the named test file; make it executable.

- [ ] **Step 5: Run the test** — Expected: every `ok` is `t`, counts as commented, and each `ERROR:` line matches the comment.

- [ ] **Step 6: Run the older tests** `rls_test.sql`, `admins_test.sql`, `requests_test.sql` on fresh DBs — Expected: unchanged results (the stubs must provide `auth.users.email_confirmed_at`, already true).

- [ ] **Step 7: Commit** `git add supabase && git commit -m "Coach referrals (database): invite_coach, one role per email, invited_coaches view"`.

### Task 2: Load invited coaches in the app

**Files:**
- Modify: `src/lib/types.ts` (Data), `src/lib/store.tsx` (loadData)

**Interfaces:**
- Consumes: view `invited_coaches`.
- Produces: `InvitedCoach = { id: string; name: string; email: string; user_id: string | null; invited_by: string; created_at: string }`, `Data.invitedCoaches: InvitedCoach[]` (empty in player mode).

- [ ] **Step 1:** Add the type and field to `types.ts`; in `loadData` add `role === 'coach' ? must<InvitedCoach[]>(supabase.from('invited_coaches').select('*').eq('invited_by', cid).order('created_at')) : Promise.resolve([])` to the `Promise.all` and `invitedCoaches` to the returned object.
- [ ] **Step 2:** `npm run build` — Expected: passes.
- [ ] **Step 3:** Commit `git commit -am "Load invited coaches"`.

### Task 3: Coaches panel in Settings

**Files:**
- Modify: `src/coach/Settings.tsx` (new `CoachesPanel` rendered after `<AccountPanel />`), `src/coach/Players.tsx` (`coachInviteText`, `InviteSheet` takes optional `text`), `README.md`.

- [ ] **Step 1:** In `Players.tsx` add
```ts
export function coachInviteText(name: string, email: string, by: string) {
  return `Hi ${first(name)}! I've added you as a coach on Bandeja. You get your own calendar, players and reviews.\n\n1. Open ${window.location.origin}\n2. Tap "Create an account" and use ${email}\n3. Add your players from the Players tab.\n\n${by}`;
}
```
and give `InviteSheet` an optional `text?: string` prop used instead of `inviteText(...)` when present.
- [ ] **Step 2:** In `Settings.tsx` add `CoachesPanel`: list `d.invitedCoaches` as rows `name · email · (user_id ? 'Signed up' : 'Not signed up yet')`; form with name + email inputs and an "Invite" button calling `run(() => supabase.rpc('invite_coach', { p_email, p_name }), \`${first(name)} added\`)`; on success set state to open `<InviteSheet name email text={coachInviteText(name, email, first(d.coach.name))} title={...} />`. Help copy: "They get their own separate calendar and players. One email is either a coach or a player."
- [ ] **Step 3:** `npm run build` — Expected: passes.
- [ ] **Step 4:** README: in setup, replace "add more coaches in SQL" wording with "Coaches invite other coaches from Settings → Coaches; only the first coach is created with `create_coach`." Add `coaches_test.sql` to the test list and migration 0004 to the structure list.
- [ ] **Step 5:** Commit `git commit -am "Settings: invite other coaches"`.

### Task 4: Ship
- [ ] `supabase db push --linked --yes` (applies 0004), `git push origin main` (Vercel deploys), update `.claude/status.md`.
