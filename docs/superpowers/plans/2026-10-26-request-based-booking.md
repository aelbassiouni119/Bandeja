# Request-based booking Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Players request times, the coach confirms one request per slot, losers are told, group sessions can be joined or filled, and players get in-app notifications.

**Architecture:** One `booking_requests` table for both offered-slot and off-day requests (`slot_id` null for off days). All rules live in SECURITY DEFINER functions in `supabase/migrations/0003_requests.sql`; a `notifications` table is written only by those functions. The React app keeps its load-everything store (`src/lib/store.tsx`) and read-only helpers (`src/lib/derive.ts`); screens call `supabase.rpc(...)`.

**Tech Stack:** Postgres (Supabase), React + TypeScript + Vite. Tests: plain SQL scripts on a `postgres:16` Docker container.

**Spec:** `docs/superpowers/specs/2026-10-26-request-based-booking-design.md`

## Global Constraints

- Every new table: `enable row level security`, policies, and `grant ... to authenticated`. Never grant to `anon`.
- Every new function the app calls: `grant execute ... to authenticated`. Internal ones: `revoke execute ... from public, anon, authenticated`.
- Session size: at most 3 players (requester + 2 others, party + guests). Coach is the 4th on court.
- UI copy: plain, short sentences. Tap-to-pick over typing for the coach.
- `npm run build` must pass before each commit that touches `src/`.
- Dates are `YYYY-MM-DD` in the coach's time zone; use `public.coach_now(coach_id)` in SQL.

## Review Focus

1. Two players confirm-race: coach taps Confirm on request A while request B for the same slot was already accepted in another tab → second accept must fail with a clear message, not double-book. (Task 1 test: accept B after A.)
2. A player who was invited to a request that later loses the slot must get `filled`, not just the requester. (Task 1 test.)
3. A guest-only group request (`seats = 3`, 1 guest) must count the guest as a seat so a 3rd player cannot join. (Task 1 test.)
4. Cancelling a request that was already accepted must be refused. (Task 1 test.)
5. A player with `allow_invites = false` must not appear in another player's picker, but their own open group request must still show their name on the open-sessions list. (Task 1 test, Task 3 UI falls back to "Player" otherwise.)

---

### Task 1: Migration `0003_requests.sql` with behaviour test

**Files:**
- Create: `supabase/migrations/0003_requests.sql`
- Create: `supabase/tests/requests_test.sql`

**Interfaces:**
- Consumes: everything in `0001_init.sql` and `0002_admins.sql`.
- Produces (called by the app): `request_session(p_coach uuid, p_day date, p_time time, p_kind text, p_party uuid[], p_guests text[], p_slot uuid default null, p_seats int default 1) returns uuid`, `cancel_request(p_id uuid)`, `join_group_request(p_id uuid)`, `assign_to_request(p_id uuid, p_player uuid)`, `decline_request(p_id uuid)`, `accept_requests(p_ids uuid[]) returns int` (same signature, new behaviour). Table `notifications`. Columns on `booking_requests`: `slot_id`, `seats`, `decline_reason`; status may be `cancelled`. `book_slot` is dropped.

- [ ] **Step 1: Write the test** `supabase/tests/requests_test.sql`

```sql
-- Behaviour test for request-based booking. Run after stubs + 0001 + 0002 + 0003 on a fresh database.
\set ON_ERROR_STOP 0
insert into auth.users (id,email,email_confirmed_at) values
 ('00000000-0000-0000-0000-00000000000c','coach@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000a1','lena@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000b2','marco@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000c3','sofia@x.ch',now()),
 ('00000000-0000-0000-0000-0000000000d4','nora@x.ch',now());
select public.create_coach('coach@x.ch','Hassan') as coach_id \gset

set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
insert into players (coach_id,name,email,level) values
 (:'coach_id','Lena H','lena@x.ch',3),(:'coach_id','Marco B','marco@x.ch',3),(:'coach_id','Sofia K','sofia@x.ch',3),(:'coach_id','Nora F','nora@x.ch',3);
update players set allow_invites = false where email = 'nora@x.ch';
insert into slots (coach_id,day,start_time,status) values (:'coach_id', current_date+3,'17:30','draft'),(:'coach_id', current_date+3,'19:00','draft');
select public.release_slots(:'coach_id') as released;                                   -- 2
select id as s1 from slots where start_time='17:30' \gset
select id as s2 from slots where start_time='19:00' \gset
reset role;
select id as lena from players where email='lena@x.ch' \gset
select id as marco from players where email='marco@x.ch' \gset
select id as sofia from players where email='sofia@x.ch' \gset
select id as nora from players where email='nora@x.ch' \gset

-- visibility: everyone with allow_invites, except Nora
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select 'lena mates' t, string_agg(name, ',' order by name) from player_cards where id <> :'lena';   -- Marco B,Sofia K
select 'lena sees players table' t, count(*) from players;                                        -- 1

-- book_slot is gone
select public.book_slot(:'s1');                                                                   -- error: does not exist

-- party rules: 2 others ok, 3 others rejected
select public.request_session(:'coach_id', null, null, 'group', array[:'marco',:'sofia']::uuid[], '{Tom}', :'s1', 3);  -- error: up to 2 others
select public.request_session(:'coach_id', null, null, 'group', array[:'marco']::uuid[], '{}', :'s1', 3) as r_lena \gset   -- ok
select 'lena request seats' t, seats, slot_id = :'s1' as on_slot, day = current_date+3 as day_ok from booking_requests where id = :'r_lena';  -- 3,t,t
select public.request_session(:'coach_id', null, null, 'private', '{}', '{}', :'s1', 1);           -- error: already requested
select 'marco got invite' t, count(*) from notifications where player_id = :'marco' and kind = 'invite';   -- 1 (coach view later)
reset role;

-- Marco joins Lena's request by invite; Sofia requests the same slot alone
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select 'marco sees invite' t, count(*) from notifications where kind='invite';                   -- 1
select public.respond_invite('request', :'r_lena', true);
select 'marco in party' t, status from request_party where request_id = :'r_lena' and player_id = :'marco';   -- joined
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.request_session(:'coach_id', null, null, 'private', '{}', '{}', :'s1', 1) as r_sofia \gset
-- open group sessions are visible to everyone; Sofia can see Lena's and it has 1 seat left
select 'sofia sees open group' t, count(*) from booking_requests where id = :'r_lena';            -- 1
select 'sofia sees its party' t, count(*) from request_party where request_id = :'r_lena';         -- 1
select public.join_group_request(:'r_lena');                                                       -- ok (3rd seat)
select 'sofia joined' t, status from request_party where request_id = :'r_lena' and player_id = :'sofia';   -- joined
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d4';
select public.join_group_request(:'r_lena');                                                       -- error: full
reset role;

-- coach confirms Lena's request: slot booked, Sofia's own request declined as filled, notifications
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select 'coach sees requests on s1' t, count(*) from booking_requests where slot_id = :'s1' and status='open';   -- 2
select public.accept_requests(array[:'r_lena']::uuid[]);                                           -- 1
select 'slot booked by lena' t, status = 'booked' and booked_by = :'lena' and request_id = :'r_lena' as ok from slots where id = :'s1';   -- t
select 'slot party copied' t, count(*) from slot_party where slot_id = :'s1' and status='joined';  -- 2
select 'sofia declined filled' t, status, decline_reason from booking_requests where id = :'r_sofia';   -- declined, filled
select 'notifs' t, player_id = :'lena' as lena, kind from notifications where kind in ('group_confirmed','filled') order by kind, lena;
-- expected: filled → sofia (she was also in lena's group, but her OWN request lost; she gets group_confirmed for lena's and filled for hers)
select public.accept_requests(array[:'r_sofia']::uuid[]);                                          -- 0 (not open any more)
reset role;

-- cancel: Marco requests s2 with Lena, Lena joins, Marco cancels → Lena notified; cancelling an accepted one fails
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.request_session(:'coach_id', null, null, 'group', array[:'lena']::uuid[], '{}', :'s2', 2) as r_marco \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.respond_invite('request', :'r_marco', true);
select public.cancel_request(:'r_lena');                                                           -- error: not open
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b2';
select public.cancel_request(:'r_marco');
select 'marco cancelled' t, status from booking_requests where id = :'r_marco';                    -- cancelled
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select 'lena got cancelled' t, count(*) from notifications where kind='cancelled';                 -- 1
-- notifications: only read_at may change, no inserts
update notifications set read_at = now() where kind='cancelled';                                   -- ok
update notifications set text = 'x' where kind='cancelled';                                        -- error
insert into notifications (coach_id, player_id, kind, text) values (:'coach_id', :'lena', 'filled', 'x');   -- error
reset role;

-- coach: assign Nora to an open group request with free seats, and decline by hand
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select public.request_session(:'coach_id', null, null, 'group', '{}', '{}', :'s2', 3) as r_sofia2 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select public.assign_to_request(:'r_sofia2', :'nora');
select 'nora assigned' t, status from request_party where request_id = :'r_sofia2' and player_id = :'nora';   -- joined
select public.decline_request(:'r_sofia2');
select 'declined by coach' t, status, decline_reason from booking_requests where id = :'r_sofia2'; -- declined, coach
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c3';
select 'sofia got declined' t, count(*) from notifications where kind='declined';                  -- 1
reset role;
```

- [ ] **Step 2: Run it before the migration exists** (fresh container, stubs + 0001 + 0002, then the test). Expected: errors on every new function ("does not exist"), `book_slot` still exists. This proves the test exercises new code.

```bash
docker run --rm -d --name bandeja-test -e POSTGRES_PASSWORD=x postgres:16
run() { docker exec -i bandeja-test psql -U postgres -v ON_ERROR_STOP=1 -q "$@"; }
run < supabase/tests/supabase_stubs.sql && run < supabase/migrations/0001_init.sql && run < supabase/migrations/0002_admins.sql
docker exec -i bandeja-test psql -U postgres -tA < supabase/tests/requests_test.sql
```

- [ ] **Step 3: Write the migration** `supabase/migrations/0003_requests.sql`

```sql
-- Bandeja: request-based booking, open group sessions, in-app notifications.
-- Players request times (offered slots or off days); the coach confirms one request per slot.
-- See docs/superpowers/specs/2026-10-26-request-based-booking-design.md

-- ---------------------------------------------------------------- booking_requests
alter table public.booking_requests
  add column slot_id        uuid references public.slots(id) on delete cascade,
  add column seats          int  not null default 1 check (seats between 1 and 3),
  add column decline_reason text check (decline_reason in ('filled','coach'));
alter table public.booking_requests drop constraint booking_requests_status_check;
alter table public.booking_requests add constraint booking_requests_status_check
  check (status in ('open','accepted','declined','cancelled'));
alter table public.booking_requests add foreign key (slot_id, coach_id) references public.slots(id, coach_id) on delete cascade;
create index on public.booking_requests (slot_id);
create unique index requests_one_open_per_slot on public.booking_requests (slot_id, player_id) where status = 'open' and slot_id is not null;

-- ---------------------------------------------------------------- notifications
create table public.notifications (
  id         uuid primary key default gen_random_uuid(),
  coach_id   uuid not null references public.coaches(id) on delete cascade,
  player_id  uuid not null references public.players(id) on delete cascade,
  kind       text not null check (kind in ('confirmed','filled','invite','invite_answer','cancelled','group_joined','group_confirmed','declined')),
  text       text not null,
  ref_kind   text check (ref_kind in ('request','slot')),
  ref_id     uuid,
  read_at    timestamptz,
  created_at timestamptz not null default now()
);
create index on public.notifications (player_id, created_at desc);
alter table public.notifications add foreign key (player_id, coach_id) references public.players(id, coach_id) on delete cascade;
alter table public.notifications enable row level security;
grant select, update on public.notifications to authenticated;
create policy notifications_coach_read on public.notifications for select to authenticated
  using (public.is_coach(coach_id));
create policy notifications_own_read on public.notifications for select to authenticated
  using (player_id in (select public.my_player_ids()));
create policy notifications_own_update on public.notifications for update to authenticated
  using (player_id in (select public.my_player_ids())) with check (player_id in (select public.my_player_ids()));
-- Players may only mark a notification as read.
create or replace function public.guard_notification_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if (to_jsonb(new) - 'read_at') <> (to_jsonb(old) - 'read_at') then raise exception 'Only read_at can change.'; end if;
  return new;
end $$;
create trigger guard_notification_update before update on public.notifications
  for each row execute function public.guard_notification_update();

-- internal: write one notification per player (duplicates and nulls dropped)
create or replace function public.notify(p_coach uuid, p_players uuid[], p_kind text, p_text text, p_ref_kind text, p_ref uuid) returns void
language sql security definer set search_path = public as $$
  insert into notifications (coach_id, player_id, kind, text, ref_kind, ref_id)
  select p_coach, x, p_kind, p_text, p_ref_kind, p_ref from (select distinct unnest(p_players) x) u where x is not null
$$;
-- internal: requester + everyone who joined
create or replace function public.request_people(rid uuid) returns uuid[]
language sql stable security definer set search_path = public as $$
  select array(select player_id from booking_requests where id = rid
               union select player_id from request_party where request_id = rid and status = 'joined')
$$;
-- internal: "Fri 3 Nov, 18:00"
create or replace function public.when_text(d date, t time) returns text
language sql immutable as $$ select to_char(d, 'Dy FMDD Mon') || ', ' || to_char(t, 'HH24:MI') $$;
create or replace function public.first_name(pid uuid) returns text
language sql stable security definer set search_path = public as $$ select split_part(name, ' ', 1) from players where id = pid $$;
-- open group requests of my coach that still have a free seat or that I'm part of (for the Book page)
create or replace function public.open_group_request_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select r.id from booking_requests r
  where r.status = 'open' and r.kind = 'group' and r.coach_id in (select public.my_coaches_as_player())
$$;

-- ---------------------------------------------------------------- visibility: everyone who allows invites
create or replace function public.my_mates() returns setof uuid
language sql stable security definer set search_path = public as $$
  select p.id from players p
  where p.coach_id in (select public.my_coaches_as_player()) and p.allow_invites and p.user_id is distinct from auth.uid()
$$;
create or replace function public.can_see_player(pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select pid in (select public.my_player_ids())
      or exists (select 1 from players p where p.id = pid and public.is_coach(p.coach_id))
      or exists (select 1 from players p where p.id = pid and p.allow_invites and p.coach_id in (select public.my_coaches_as_player()))
      or pid in (select gm.player_id from group_members gm where gm.group_id in (select public.my_group_ids()))
      or exists (select 1 from booking_requests r where r.id in (select public.open_group_request_ids())
                 and (r.player_id = pid or exists (select 1 from request_party rp where rp.request_id = r.id and rp.player_id = pid)))
      or exists (select 1 from slots s left join slot_party sp on sp.slot_id = s.id
                 where (s.booked_by = pid or sp.player_id = pid)
                   and (s.booked_by in (select public.my_player_ids())
                        or exists (select 1 from slot_party x where x.slot_id = s.id and x.player_id in (select public.my_player_ids()))))
      or exists (select 1 from booking_requests r left join request_party rp on rp.request_id = r.id
                 where (r.player_id = pid or rp.player_id = pid)
                   and (r.player_id in (select public.my_player_ids())
                        or exists (select 1 from request_party x where x.request_id = r.id and x.player_id in (select public.my_player_ids()))))
$$;
-- players may read open group requests (and their party) to join them
create policy requests_open_group on public.booking_requests for select to authenticated
  using (id in (select public.open_group_request_ids()));
create policy request_party_open_group on public.request_party for select to authenticated
  using (request_id in (select public.open_group_request_ids()));

-- ---------------------------------------------------------------- party size: 3 players, coach is the 4th
create or replace function public.check_party(p_party uuid[], p_guests text[]) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(array_length(p_party,1),0) + coalesce(array_length(p_guests,1),0) > 2 then
    raise exception 'A session is you and up to 2 others. The coach plays too.';
  end if;
  if exists (select 1 from unnest(coalesce(p_party,'{}')) x where x is null or x not in (select public.my_mates())) then
    raise exception 'You can only invite players who allow invites.';
  end if;
end $$;
-- seats taken on a request: requester + joined and pending party + guests
create or replace function public.request_seats_taken(rid uuid) returns int
language sql stable security definer set search_path = public as $$
  select 1 + (select count(*)::int from request_party where request_id = rid and status <> 'declined')
           + coalesce(array_length((select guests from booking_requests where id = rid), 1), 0)
$$;

-- ---------------------------------------------------------------- booking is gone; everything is a request
drop function public.book_slot(uuid, uuid[], text[]);
drop function public.request_session(uuid, date, time, text, uuid[], text[]);

create or replace function public.request_session(p_coach uuid, p_day date, p_time time, p_kind text default 'private',
                                                  p_party uuid[] default '{}', p_guests text[] default '{}',
                                                  p_slot uuid default null, p_seats int default 1)
returns uuid language plpgsql security definer set search_path = public as $$
declare me players; c coaches; s slots; rid uuid; today date; d date; t time; seats int;
begin
  select * into me from players where user_id = auth.uid() and coach_id = p_coach;
  if me.id is null then raise exception 'You are not a player of this coach.'; end if;
  select * into c from coaches where id = p_coach;
  perform pg_advisory_xact_lock(hashtext(me.id::text));
  today := public.coach_now(p_coach)::date;
  if p_kind not in ('private','group') then raise exception 'Unknown session type.'; end if;
  if p_slot is not null then
    select * into s from slots where id = p_slot and coach_id = p_coach for update;
    if s.id is null or s.status <> 'open' or s.kind <> 'private' then raise exception 'That time is no longer offered.'; end if;
    if (s.day + s.start_time) <= public.coach_now(p_coach) then raise exception 'That time has already passed.'; end if;
    if exists (select 1 from booking_requests r where r.slot_id = p_slot and r.player_id = me.id and r.status = 'open') then
      raise exception 'You already requested that time.';
    end if;
    d := s.day; t := s.start_time;
  else
    d := p_day; t := p_time;
    if d is null or t is null then raise exception 'Pick a day and a time.'; end if;
    if d <= today or d > today + 14 then raise exception 'Pick a day within the next two weeks.'; end if;
    if not exists (select 1 from work_days w where w.coach_id = p_coach and w.day = d) and today > d - c.cutoff_days then
      raise exception 'It''s too late to open that day. Pick another day.';
    end if;
  end if;
  perform public.check_limits(me.id, d);
  if p_kind = 'group' then
    perform public.check_party(p_party, p_guests);
    seats := greatest(coalesce(p_seats, 1), 1 + coalesce(array_length(p_party,1),0) + coalesce(array_length(p_guests,1),0));
    if seats < 2 or seats > 3 then raise exception 'A group session is 2 or 3 players.'; end if;
  else
    seats := 1;
  end if;
  insert into booking_requests (coach_id, player_id, day, start_time, kind, guests, slot_id, seats)
    values (p_coach, me.id, d, t, p_kind, case when p_kind = 'group' then coalesce(p_guests,'{}') else '{}' end, p_slot, seats)
    returning id into rid;
  if p_kind = 'group' then
    insert into request_party (request_id, player_id, coach_id) select rid, x, p_coach from unnest(coalesce(p_party,'{}')) x;
    perform public.notify(p_coach, p_party, 'invite',
      public.first_name(me.id) || ' invited you to play on ' || public.when_text(d, t) || '.', 'request', rid);
  end if;
  return rid;
end $$;

create or replace function public.cancel_request(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r booking_requests;
begin
  select * into r from booking_requests where id = p_id and player_id in (select public.my_player_ids()) for update;
  if r.id is null then raise exception 'Request not found.'; end if;
  if r.status <> 'open' then raise exception 'That request is no longer open.'; end if;
  update booking_requests set status = 'cancelled' where id = p_id;
  perform public.notify(r.coach_id,
    array(select player_id from request_party where request_id = p_id and status = 'joined'), 'cancelled',
    public.first_name(r.player_id) || ' cancelled the session request for ' || public.when_text(r.day, r.start_time) || '.', 'request', p_id);
end $$;

create or replace function public.respond_invite(p_kind text, p_id uuid, p_join boolean)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid; d date; t time; host uuid; cid uuid;
begin
  if p_kind not in ('slot','request') then raise exception 'Unknown invitation type.'; end if;
  if p_kind = 'slot' then
    select sp.player_id, s.day, s.start_time, s.booked_by, s.coach_id into me, d, t, host, cid
      from slot_party sp join slots s on s.id = sp.slot_id
      where sp.slot_id = p_id and sp.player_id in (select public.my_player_ids());
  else
    select rp.player_id, r.day, r.start_time, r.player_id, r.coach_id into me, d, t, host, cid
      from request_party rp join booking_requests r on r.id = rp.request_id
      where rp.request_id = p_id and r.status = 'open' and rp.player_id in (select public.my_player_ids());
  end if;
  if me is null then raise exception 'Invitation not found.'; end if;
  perform pg_advisory_xact_lock(hashtext(me::text));
  if p_join then perform public.check_limits(me, d); end if;
  if p_kind = 'slot' then
    update slot_party set status = case when p_join then 'joined' else 'declined' end where slot_id = p_id and player_id = me;
  else
    update request_party set status = case when p_join then 'joined' else 'declined' end where request_id = p_id and player_id = me;
  end if;
  perform public.notify(cid, array[host], 'invite_answer',
    public.first_name(me) || case when p_join then ' is in for ' else ' can''t make it on ' end || public.when_text(d, t) || '.', p_kind, p_id);
end $$;

create or replace function public.join_group_request(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r booking_requests; me uuid;
begin
  select * into r from booking_requests where id = p_id for update;
  if r.id is null or r.status <> 'open' or r.kind <> 'group' then raise exception 'That group session is no longer open.'; end if;
  select id into me from players where user_id = auth.uid() and coach_id = r.coach_id;
  if me is null then raise exception 'You are not a player of this coach.'; end if;
  if me = r.player_id or exists (select 1 from request_party where request_id = p_id and player_id = me) then
    raise exception 'You are already in that session.';
  end if;
  if public.request_seats_taken(p_id) >= r.seats then raise exception 'That group session is full.'; end if;
  perform pg_advisory_xact_lock(hashtext(me::text));
  perform public.check_limits(me, r.day);
  insert into request_party (request_id, player_id, coach_id, status) values (p_id, me, r.coach_id, 'joined');
  perform public.notify(r.coach_id, array[r.player_id], 'group_joined',
    public.first_name(me) || ' joined your group session on ' || public.when_text(r.day, r.start_time) || '.', 'request', p_id);
end $$;

create or replace function public.assign_to_request(p_id uuid, p_player uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r booking_requests;
begin
  select * into r from booking_requests where id = p_id for update;
  if r.id is null or not public.is_coach(r.coach_id) then raise exception 'Not allowed.'; end if;
  if r.status <> 'open' or r.kind <> 'group' then raise exception 'That group session is no longer open.'; end if;
  if not exists (select 1 from players where id = p_player and coach_id = r.coach_id) then raise exception 'Not your player.'; end if;
  if p_player = r.player_id or exists (select 1 from request_party where request_id = p_id and player_id = p_player) then
    raise exception 'They are already in that session.';
  end if;
  if public.request_seats_taken(p_id) >= r.seats then raise exception 'That group session is full.'; end if;
  insert into request_party (request_id, player_id, coach_id, status) values (p_id, p_player, r.coach_id, 'joined');
  perform public.notify(r.coach_id, array[p_player], 'invite',
    (select split_part(name, ' ', 1) from coaches where id = r.coach_id) || ' added you to a group session on ' || public.when_text(r.day, r.start_time) || '.', 'request', p_id);
end $$;

create or replace function public.decline_request(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r booking_requests;
begin
  select * into r from booking_requests where id = p_id for update;
  if r.id is null or not public.is_coach(r.coach_id) then raise exception 'Not allowed.'; end if;
  if r.status <> 'open' then raise exception 'That request is no longer open.'; end if;
  update booking_requests set status = 'declined', decline_reason = 'coach' where id = p_id;
  perform public.notify(r.coach_id, public.request_people(p_id), 'declined',
    'Your coach can''t do ' || public.when_text(r.day, r.start_time) || '. Pick another time.', 'request', p_id);
end $$;

-- Coach: accept requests. Books the offered slot (or creates one on an off day), declines competing
-- requests on the same slot as 'filled', and notifies everyone involved.
create or replace function public.accept_requests(p_ids uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare r booking_requests; s slots; sid uuid; n int := 0; c coaches; lost uuid; txt text;
begin
  for r in select * from booking_requests where id = any(p_ids) and status = 'open' for update loop
    if not public.is_coach(r.coach_id) then raise exception 'Not allowed.'; end if;
    select * into c from coaches where id = r.coach_id;
    if r.slot_id is not null then
      select * into s from slots where id = r.slot_id for update;
      if s.status <> 'open' then raise exception 'That time was already given to someone else.'; end if;
      update slots set status = 'booked', booked_by = r.player_id, guests = r.guests, request_id = r.id where id = s.id;
      sid := s.id;
    else
      if not exists (select 1 from work_days w where w.coach_id = r.coach_id and w.day = r.day)
         and (select count(*) from booking_requests x where x.coach_id = r.coach_id and x.day = r.day and x.status = 'open') < c.off_day_min then
        raise exception '% needs % requests before you can accept. Add it as a work day to accept anyway.', to_char(r.day, 'Dy DD Mon'), c.off_day_min;
      end if;
      sid := null;
      insert into slots (coach_id, day, start_time, duration, kind, status, booked_by, guests, request_id)
        values (r.coach_id, r.day, r.start_time, c.slot_len, 'private', 'booked', r.player_id, r.guests, r.id)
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
    -- everyone else who wanted that slot
    if r.slot_id is not null then
      for lost in select id from booking_requests where slot_id = r.slot_id and status = 'open' and id <> r.id loop
        update booking_requests set status = 'declined', decline_reason = 'filled' where id = lost;
        perform public.notify(r.coach_id, public.request_people(lost), 'filled',
          public.when_text(r.day, r.start_time) || ' went to someone else. Pick another time.', 'request', lost);
      end loop;
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------- grants
revoke all on public.notifications from anon;
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function
  public.request_session(uuid, date, time, text, uuid[], text[], uuid, int),
  public.cancel_request(uuid),
  public.join_group_request(uuid),
  public.assign_to_request(uuid, uuid),
  public.decline_request(uuid),
  public.respond_invite(text, uuid, boolean),
  public.day_request_counts(date, date),
  public.release_slots(uuid),
  public.accept_requests(uuid[]),
  public.rename_skill(uuid, text, text),
  public.my_coach_ids(), public.my_player_ids(), public.my_coaches_as_player(), public.is_coach(uuid),
  public.my_group_ids(), public.my_mates(), public.my_slot_ids(), public.my_request_ids(),
  public.open_group_request_ids(), public.can_see_player(uuid), public.can_write_avatar(text)
  to authenticated;
-- Internal only (no grant): notify, request_people, when_text, first_name, request_seats_taken, check_party,
-- check_limits, count_sessions, coach_now, create_coach, seed_coach_defaults, add_coach_admin, trigger functions.
```

- [ ] **Step 4: Run stubs + 0001 + 0002 + 0003 + test on a fresh container.** Check every `-- expected` comment in the test output. In particular: `lena mates` = `Marco B,Sofia K`; both `error:` lines produce an ERROR; `slot booked by lena` = t; `sofia declined filled` = `declined|filled`; the second `accept_requests` returns 0; `nora assigned` = joined. If `request_session` with `null, null` day/time fails on the slot path, the function reads `d`/`t` from the slot before validating; fix order.
- [ ] **Step 5: Re-run `rls_test.sql` and `admins_test.sql`** on fresh containers with 0003 applied. `rls_test.sql` calls `book_slot`, which is gone: those lines now error, and the "marco sees slots / party rows" expectations change. Update `rls_test.sql`: replace its `book_slot` calls with `request_session(..., p_slot => :'s1', ...)` followed by a coach `accept_requests`, and change the party-limit line to 3 others. Keep the file's expected values in its comments current.
- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/0003_requests.sql supabase/tests/requests_test.sql supabase/tests/rls_test.sql
git commit -m "Request-based booking, open group sessions and notifications (database)"
```

---

### Task 2: Types, store, derive helpers

**Files:**
- Modify: `src/lib/types.ts` (Request, new Notification, Data)
- Modify: `src/lib/store.tsx:36-60` (load notifications)
- Modify: `src/lib/derive.ts` (new helpers; move `matesOf` here)
- Modify: `src/player/PlayerApp.tsx:140-145` (remove `matesOf`, re-export from derive)

**Interfaces:**
- Produces: `Request.slot_id: string | null`, `Request.seats: number`, `Request.decline_reason: 'filled' | 'coach' | null`, `Request.status` adds `'cancelled'`. `Notification = { id; player_id; kind; text; ref_kind; ref_id; read_at; created_at }`. `Data.notifications: Notification[]`. Helpers: `matesOf(d)`, `myRequestFor(d, slotId, pid)`, `openGroupRequests(d, pid)`, `seatsTaken(d, r)`, `unreadCount(d)`, `seatsOfSlot(d, s)`.

- [ ] **Step 1: types.ts**

```ts
export type Request = {
  id: string; coach_id: string; player_id: string; day: string; start_time: string; kind: 'private' | 'group';
  guests: string[]; status: 'open' | 'accepted' | 'declined' | 'cancelled'; created_at: string;
  slot_id: string | null; seats: number; decline_reason: 'filled' | 'coach' | null;
};
export type NotifKind = 'confirmed' | 'filled' | 'invite' | 'invite_answer' | 'cancelled' | 'group_joined' | 'group_confirmed' | 'declined';
export type Notification = { id: string; player_id: string; kind: NotifKind; text: string; ref_kind: 'request' | 'slot' | null; ref_id: string | null; read_at: string | null; created_at: string };
```
Add `notifications: Notification[];  // player: own, newest first. coach: empty` to `Data`.

- [ ] **Step 2: store.tsx** add to the `Promise.all` list, after `counts`:

```ts
role === 'player' ? must<Data['notifications']>(supabase.from('notifications').select('*').eq('player_id', me!.id).order('created_at', { ascending: false }).limit(50)) : Promise.resolve([]),
```
and destructure it as `notifications`, pass through in the returned `data`.

- [ ] **Step 3: derive.ts** append:

```ts
// ---------- requests ----------
export const matesOf = (d: Data) => d.cards.filter((c) => c.id !== d.me?.id && c.allow_invites).sort((a, b) => a.name.localeCompare(b.name));
export const myRequestFor = (d: Data, slotId: string, pid: string) =>
  d.requests.find((r) => r.slot_id === slotId && r.status === 'open' && (r.player_id === pid || reqParty(d, r.id).some((p) => p.player_id === pid && p.status !== 'declined')));
export const seatsTaken = (d: Data, r: Request) => 1 + reqParty(d, r.id).filter((p) => p.status !== 'declined').length + r.guests.length;
export const inRequest = (d: Data, r: Request, pid: string) => r.player_id === pid || reqParty(d, r.id).some((p) => p.player_id === pid);
// open group requests of my coach that I'm not in and that still have a seat
export const openGroupRequests = (d: Data, pid: string, nowKey: string) =>
  d.requests.filter((r) => r.status === 'open' && r.kind === 'group' && slotKey(r) > nowKey && !inRequest(d, r, pid) && seatsTaken(d, r) < r.seats)
    .sort((a, b) => slotKey(a).localeCompare(slotKey(b)));
export const unreadCount = (d: Data) => d.notifications.filter((n) => !n.read_at).length;
// "2 of 3" for a booked slot that came from a group request
export function seatsOfSlot(d: Data, s: Slot): { taken: number; of: number } | null {
  const r = s.request_id ? d.requests.find((x) => x.id === s.request_id) : undefined;
  if (!r || r.kind !== 'group') return null;
  return { taken: 1 + slotParty(d, s.id).filter((p) => p.status === 'joined').length + s.guests.length, of: r.seats };
}
export const requestsOnSlot = (d: Data, slotId: string) => d.requests.filter((r) => r.slot_id === slotId && r.status === 'open').sort((a, b) => a.created_at.localeCompare(b.created_at));
```
Update `slotLabel`: for a booked private slot append `` · ${seats.taken} of ${seats.of}`` when `seatsOfSlot` is non-null; for an open slot return `` `${n} request${n === 1 ? '' : 's'}` `` when `requestsOnSlot(d, s.id).length > 0`, else `'Offered'` / `'Offered · players first'`.
Update `countFor` comment: "book_slot" → "request_session".

- [ ] **Step 4: PlayerApp.tsx** delete the local `matesOf`, add `matesOf` to the import from `../lib/derive` wherever it was imported from `./PlayerApp` (Book.tsx line 8). Keep `PersonChip`.
- [ ] **Step 5: `npm run build`** → passes (Book.tsx still compiles because `book_slot` is only a string).
- [ ] **Step 6: Commit** `git commit -am "Types, store and helpers for request-based booking"`.

---

### Task 3: Player Book page

**Files:**
- Modify: `src/player/Book.tsx` (whole file reorganised; keep `InvitesPanel`)

**Interfaces:**
- Consumes: `request_session`, `cancel_request`, `join_group_request` RPCs; helpers from Task 2.
- Produces: `InvitesPanel` unchanged; `BookPage` sections: Offered times, Open group sessions, Request another time, Your requests, Invitations, Your upcoming sessions.

- [ ] **Step 1: PartyPicker** — max 2 others. Copy: `Who else is playing? <help>Up to 2 others ({n}/2). The coach plays too. People get an invite to confirm.</help>`; `full()` toast: `"A session is you and up to 2 others."`. Empty-state line: `"Players who allow invites show up here. Anyone else you can add by name."`. When `value.guests.length > 0` show `<p className="muted" style={{fontSize:13}}>Tell {first(d.coach.name)} who's coming.</p>`.
- [ ] **Step 2: Seats** — add `SeatsPick({ value, onChange, min })` rendering `<Pick options={[[2,'2 of us'],[3,'3 of us']]} ...>` (values as strings '2'|'3'), label `How many players?`, disabled options below `min = 1 + party + guests`.
- [ ] **Step 3: RequestSheet** replaces `BookSheet`:

```tsx
function RequestSheet({ slot, onClose }: { slot: Slot; onClose: () => void }) {
  const { d, run } = useApp();
  const [kind, setKind] = useState<'solo' | 'others'>('solo');
  const [party, setParty] = useState<Party>({ party: [], guests: [] });
  const [seats, setSeats] = useState<'2' | '3'>('2');
  const minSeats = 1 + party.party.length + party.guests.length;
  const confirm = async () => {
    const grp = kind === 'others';
    const ok = await run(() => supabase.rpc('request_session', { p_coach: d.coach.id, p_day: null, p_time: null, p_kind: grp ? 'group' : 'private',
      p_party: grp ? party.party : [], p_guests: grp ? party.guests : [], p_slot: slot.id, p_seats: grp ? Math.max(Number(seats), minSeats) : 1 }),
      `Requested ${fmt(slot.day)}, ${hm(slot.start_time)}. ${first(d.coach.name)} confirms it.`);
    if (ok) onClose();
  };
  return (
    <Sheet onClose={onClose} labelledBy="rq-h">
      <SheetHead id="rq-h" eyebrow="Request a session" title={`${fmt(slot.day)}, ${hm(slot.start_time)}`} onClose={onClose} />
      <p className="muted" style={{ margin: 0 }}>{slot.duration} min with {first(d.coach.name)}. They confirm every request.</p>
      <div className="field"><span className="lbl">Who's playing?</span><Pick options={[['solo', 'Just me'], ['others', 'Me and others']]} value={kind} onChange={setKind} /></div>
      {kind === 'others' && <><PartyPicker value={party} onChange={setParty} /><SeatsPick value={seats} onChange={setSeats} min={minSeats} /></>}
      <div className="sheet-foot"><div className="r"><button className="btn" onClick={onClose}>Cancel</button><button className="btn primary" onClick={confirm}>Send request</button></div></div>
    </Sheet>
  );
}
```
- [ ] **Step 4: BookPage** — "Offered times" panel: rows as today, but the button is `Request`, or when `myRequestFor(d, s.id, me)` exists show `<span className="pill planned">Requested</span>`. Count other requesters: `requestsOnSlot(d, s.id).length` is only mine for players (RLS), so don't show a count. Header copy: `Offered times` / sub `"Pick a time and send a request. {first(c.name)} confirms it."`. Empty: `"No offered times right now."`.
  Add panel **Open group sessions** after Offered times:
```tsx
const og = openGroupRequests(d, me, nowKey);
{og.length > 0 && <div className="panel"><h3>Open group sessions</h3>
  {og.map((r) => { const t = seatsTaken(d, r); return (
    <div className="brow" key={r.id}><span><b>{fmt(r.day)}</b> <span className="num">{hm(r.start_time)}</span> <span className="muted">· {first(nameOf(d, r.player_id))} · {t} of {r.seats}</span></span>
      {limitHit(d, me, r.day) ? <span className="muted" style={{ fontSize: 12.5 }}>Limit reached</span>
        : <button className="btn sm primary" onClick={() => run(() => supabase.rpc('join_group_request', { p_id: r.id }), `You're in. ${first(d.coach.name)} still has to confirm.`)}>Join</button>}
    </div>); })}
</div>}
```
  Keep "Request another time" (`RequestForm`), add `SeatsPick` when `kind === 'group'`, pass `p_slot: null, p_seats`. Rename "Your requests" rows: in `RequestRow`, add `cancelled` pill (`<span className="pill dec">Cancelled</span>`), `declined` text from `decline_reason`: `filled` → `"That time went to someone else"`, `coach` → `"Your coach can't do that time"`; show `{t} of {seats}` for group; a **Cancel** button (`btn sm`) when `r.status === 'open' && r.player_id === me` calling `cancel_request`. `myReqs` filter: exclude `cancelled` older than today.
- [ ] **Step 5: build, open the app as the player (Coach/Player switch), request an offered slot, cancel it, verify toasts.** `npm run build` passes.
- [ ] **Step 6: Commit** `git commit -am "Player: request offered times, join open group sessions, cancel requests"`.

---

### Task 4: Player notifications panel and badge

**Files:**
- Modify: `src/player/PlayerApp.tsx` (nav badge, `NotificationsPanel` in `Home`, privacy copy)
- Modify: `src/styles.css` (one rule for unread rows)

- [ ] **Step 1: NotificationsPanel**

```tsx
function NotificationsPanel() {
  const { d, run, today } = useApp();
  const list = d.notifications.slice(0, 12);
  if (!list.length) return null;
  const unread = list.filter((n) => !n.read_at).map((n) => n.id);
  const markRead = () => run(() => supabase.from('notifications').update({ read_at: new Date().toISOString() }).in('id', unread));
  return (
    <div className="panel"><h3>Updates {unread.length > 0 && <span className="pill open">{unread.length}</span>}{unread.length > 0 && <button className="btn sm" onClick={markRead}>Mark all read</button>}</h3>
      {list.map((n) => <div className={'req' + (n.read_at ? '' : ' unread')} key={n.id}><div className="body"><span className="muted" style={{ fontSize: 12.5 }}>{rel(n.created_at.slice(0, 10), today)}</span><div>{n.text}</div></div></div>)}
    </div>
  );
}
```
Place it first in the left column of `Home`, above `InvitesPanel`. CSS: `.req.unread{border-left:3px solid var(--accent);padding-left:10px}`.
- [ ] **Step 2: Badge** on the Home nav item: `{ to: '/home', label: 'Home', icon: 'home', badge: unreadCount(d), alert: true }`.
- [ ] **Step 3: Privacy copy** in `PlayerSettings`: label `Let other players invite me`, description `"If this is off, you won't show up when players pick who they play with. They can still add you by name as a guest."`, toasts `"Players can invite you"` / `"You're hidden from invites"`.
- [ ] **Step 4: build; as the player, confirm an unread row shows and "Mark all read" clears the badge.**
- [ ] **Step 5: Commit** `git commit -am "Player: in-app notifications"`.

---

### Task 5: Coach calendar: requests per slot, confirm, decline, assign

**Files:**
- Modify: `src/coach/Calendar.tsx` (`DayCol` slot rows, new `SlotRequestsSheet`, `AssignSheet`; `reqRow` uses `decline_request`)
- Modify: `src/styles.css` (`.slot .n` count chip)

**Interfaces:**
- Consumes: `accept_requests`, `decline_request`, `assign_to_request` RPCs; `requestsOnSlot`, `seatsTaken`, `seatsOfSlot`, `partyText`, `reqParty` from derive.

- [ ] **Step 1: Slot row** — for `s.status === 'open'`, compute `rq = requestsOnSlot(d, s.id)`; render the row as a `<button className="slot open ...">` (no `×` when `rq.length`), label from `slotLabel` and, when `rq.length`, a chip `<span className="n">{rq.length}</span>`. Click → `setSheet(s)`.
- [ ] **Step 2: SlotRequestsSheet**

```tsx
function SlotRequestsSheet({ slot, onClose }: { slot: Slot; onClose: () => void }) {
  const { d, run } = useApp();
  const rq = requestsOnSlot(d, slot.id);
  const [assign, setAssign] = useState<Request | null>(null);
  const accept = async (r: Request) => { if (await run(() => supabase.rpc('accept_requests', { p_ids: [r.id] }), `Confirmed for ${first(nameOf(d, r.player_id))}. The others were told.`)) onClose(); };
  const decline = (r: Request) => run(() => supabase.rpc('decline_request', { p_id: r.id }), 'Request declined');
  return (
    <Sheet onClose={onClose} labelledBy="sr-h">
      <SheetHead id="sr-h" eyebrow="Requests" title={`${fmt(slot.day)}, ${hm(slot.start_time)}`} onClose={onClose} />
      {rq.length === 0 && <p className="empty">No requests yet.</p>}
      {rq.map((r) => { const t = seatsTaken(d, r), pt = partyText(d, reqParty(d, r.id), r.guests); return (
        <div className="req" key={r.id}><Avatar name={nameOf(d, r.player_id)} path={photoOf(d, r.player_id)} />
          <div className="body"><b>{nameOf(d, r.player_id)}</b> <span className="muted">· {r.kind === 'group' ? `Group · ${t} of ${r.seats}` : 'Private'}</span>
            {pt && <div className="party">{pt}</div>}
            <div className="acts"><button className="btn sm primary" onClick={() => accept(r)}>Confirm</button>
              {r.kind === 'group' && t < r.seats && <button className="btn sm" onClick={() => setAssign(r)}>Add player</button>}
              <button className="btn sm" onClick={() => decline(r)}>Decline</button></div>
          </div></div>); })}
      {assign && <AssignSheet r={assign} onClose={() => setAssign(null)} />}
    </Sheet>
  );
}
```
- [ ] **Step 3: AssignSheet** — a `Sheet` listing `d.players` not already in the request (`!inRequest(d, r, p.id)`), sorted by name, each a `<button className="btn">` with `Avatar` + name, calling `assign_to_request({ p_id: r.id, p_player: p.id })` with toast `` `${first(p.name)} added` `` then `onClose()`.
- [ ] **Step 4: Off-day request rows** (`reqRow`): `decline` now calls `supabase.rpc('decline_request', { p_id: r.id })`. Show `· {t} of {seats}` for group requests and an "Add" mini button opening `AssignSheet` when seats remain. Booked private slots coming from a group request show `seatsOfSlot` via `slotLabel` (done in Task 2).
- [ ] **Step 5: Legend** — rename "Open" to "Offered". `ReleaseBanner` copy: "{booked} confirmed in the app · {open} still offered". `ReleaseSheet` step 1 copy: "Players in the app can request these first, for {h} hours. You confirm each one."
- [ ] **Step 6: CSS** `.slot .n{margin-left:auto;font-size:11.5px;font-weight:600;padding:1px 6px;border-radius:999px;background:var(--accent);color:#fff}`.
- [ ] **Step 7: build; as coach, confirm one of two requests on the same slot; switch to player and check the notification text.**
- [ ] **Step 8: Commit** `git commit -am "Coach: confirm, decline and fill requests from the calendar"`.

---

### Task 6: Docs, deploy

**Files:**
- Modify: `README.md` ("How it's built", "Not in this first version")
- Modify: `.claude/status.md`

- [ ] **Step 1: README** — in "How it's built" add `0003_requests.sql — request-based booking (players request, coach confirms), open group sessions, in-app notifications.` Change the player sentence at the top: "book slots" → "request times (players get first pick before the WhatsApp group), the coach confirms". Under "Not in this first version" add: `Delivering notifications by email or push. They are stored in the notifications table and shown in the app; sending them out still needs a mail service and a server function.`
- [ ] **Step 2: Push migration** `supabase db push --linked --yes`, then `git push origin main` (Vercel deploys).
- [ ] **Step 3: Smoke test on the live app** with the Coach/Player switch: offer a slot, request it as player, confirm as coach, see the notification.
- [ ] **Step 4: status.md** update Standing / Done / Next.
