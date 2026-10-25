-- Bandeja: padel coaching app
-- Schema, row level security and booking functions.
--
-- Multi-trainer ready: every row belongs to a coach (coach_id). Today there is one coach,
-- but more trainers, each with their own players, can be added later without a rebuild.
--
-- Data API note: "Automatically expose new tables" is OFF in this project, so every table
-- and function below is granted to `authenticated` explicitly. Nothing is granted to `anon`.

-- ---------------------------------------------------------------- coaches
create table public.coaches (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid unique references auth.users(id) on delete set null,
  email           text not null unique check (email = lower(email)),
  name            text not null,
  photo_path      text,
  timezone        text not null default 'Europe/Zurich',
  -- booking rules
  slot_len        int  not null default 90  check (slot_len in (60, 90, 120)),
  priority_hours  int  not null default 24  check (priority_hours between 1 and 168),
  off_day_min     int  not null default 4   check (off_day_min between 1 and 20),
  cutoff_days     int  not null default 2   check (cutoff_days between 0 and 14),
  max_day         int  not null default 2   check (max_day between 0 and 20),   -- 0 = no limit
  max_week        int  not null default 3   check (max_week between 0 and 50),  -- 0 = no limit
  wa_template     text not null default E'New padel slots are open 🎾\n{slots}\nReply here or book in the Bandeja app.',
  -- level test scale (Hassan's sheet): lowest points per level on a 10–50 scale, decimal per point
  bands           int[] not null default '{10,16,22,28,34,40,46}',
  band_step       numeric(4,2) not null default 0.15,
  created_at      timestamptz not null default now()
);

-- ---------------------------------------------------------------- players
create table public.players (
  id             uuid primary key default gen_random_uuid(),
  coach_id       uuid not null references public.coaches(id) on delete cascade,
  user_id        uuid references auth.users(id) on delete set null,
  name           text not null check (length(trim(name)) >= 2),
  email          text not null check (email = lower(email)),
  phone          text,
  photo_path     text,
  level          numeric(4,2) not null default 2 check (level between 1 and 7),
  since          date not null default current_date,
  allow_invites  boolean not null default true,
  notif          jsonb not null default '{"slots":true,"reminders":true,"reviews":true,"invites":true}',
  created_at     timestamptz not null default now(),
  unique (coach_id, email),
  unique (coach_id, user_id)
);
create index on public.players (user_id);

create table public.level_history (
  id         uuid primary key default gen_random_uuid(),
  coach_id   uuid not null references public.coaches(id) on delete cascade,
  player_id  uuid not null references public.players(id) on delete cascade,
  day        date not null,
  level      numeric(4,2) not null check (level between 1 and 7),
  unique (player_id, day)
);

-- ---------------------------------------------------------------- groups
create table public.groups (
  id         uuid primary key default gen_random_uuid(),
  coach_id   uuid not null references public.coaches(id) on delete cascade,
  name       text not null check (length(trim(name)) >= 1),
  created_at timestamptz not null default now()
);
create table public.group_members (
  group_id   uuid not null references public.groups(id) on delete cascade,
  player_id  uuid not null references public.players(id) on delete cascade,
  coach_id   uuid not null references public.coaches(id) on delete cascade,
  primary key (group_id, player_id)
);

-- ---------------------------------------------------------------- the coach's own lists
-- Level test skills (editable). Seeded with Hassan's 7 skills.
create table public.test_skills (
  id           uuid primary key default gen_random_uuid(),
  coach_id     uuid not null references public.coaches(id) on delete cascade,
  position     int  not null default 0,
  name         text not null,
  weight       int  not null default 1 check (weight between 1 and 3),
  descriptions text[] not null default '{"","","","",""}',
  unique (coach_id, name)
);
-- Tap-to-pick review options: 'well' (went well), 'focus' (work on next, with a tip), 'flag' (coach-only note)
create table public.review_options (
  id         uuid primary key default gen_random_uuid(),
  coach_id   uuid not null references public.coaches(id) on delete cascade,
  kind       text not null check (kind in ('well','focus','flag')),
  label      text not null,
  tip        text,
  position   int  not null default 0,
  unique (coach_id, kind, label)
);

-- ---------------------------------------------------------------- calendar
create table public.work_days (
  coach_id uuid not null references public.coaches(id) on delete cascade,
  day      date not null,
  primary key (coach_id, day)
);
create table public.releases (
  id              uuid primary key default gen_random_uuid(),
  coach_id        uuid not null references public.coaches(id) on delete cascade,
  released_at     timestamptz not null default now(),
  priority_until  timestamptz not null,
  posted          boolean not null default false
);
create table public.slots (
  id          uuid primary key default gen_random_uuid(),
  coach_id    uuid not null references public.coaches(id) on delete cascade,
  day         date not null,
  start_time  time not null,
  duration    int  not null default 90 check (duration between 30 and 240),
  kind        text not null default 'private' check (kind in ('private','group')),
  group_id    uuid references public.groups(id) on delete cascade,
  status      text not null default 'draft' check (status in ('draft','open','booked')),
  booked_by   uuid references public.players(id) on delete set null,
  guests      text[] not null default '{}',
  release_id  uuid references public.releases(id) on delete set null,
  request_id  uuid,
  created_at  timestamptz not null default now(),
  check (kind = 'private' or group_id is not null),
  unique (coach_id, day, start_time)
);
create index on public.slots (coach_id, day);
create table public.slot_party (
  slot_id    uuid not null references public.slots(id) on delete cascade,
  player_id  uuid not null references public.players(id) on delete cascade,
  coach_id   uuid not null references public.coaches(id) on delete cascade,
  status     text not null default 'pending' check (status in ('pending','joined','declined')),
  primary key (slot_id, player_id)
);
create table public.booking_requests (
  id          uuid primary key default gen_random_uuid(),
  coach_id    uuid not null references public.coaches(id) on delete cascade,
  player_id   uuid not null references public.players(id) on delete cascade,
  day         date not null,
  start_time  time not null,
  kind        text not null default 'private' check (kind in ('private','group')),
  guests      text[] not null default '{}',
  status      text not null default 'open' check (status in ('open','accepted','declined')),
  created_at  timestamptz not null default now()
);
create index on public.booking_requests (coach_id, day);
create table public.request_party (
  request_id uuid not null references public.booking_requests(id) on delete cascade,
  player_id  uuid not null references public.players(id) on delete cascade,
  coach_id   uuid not null references public.coaches(id) on delete cascade,
  status     text not null default 'pending' check (status in ('pending','joined','declined')),
  primary key (request_id, player_id)
);

-- ---------------------------------------------------------------- reviews, tests, asks
create table public.reviews (
  id          uuid primary key default gen_random_uuid(),
  coach_id    uuid not null references public.coaches(id) on delete cascade,
  player_id   uuid not null references public.players(id) on delete cascade,
  slot_id     uuid references public.slots(id) on delete set null,
  group_id    uuid references public.groups(id) on delete set null,
  day         date not null,
  duration    int  not null default 90,
  mood        text not null check (mood in ('great','good','tough')),
  ratings     jsonb not null default '{}',   -- {"Wall play": 3, ...} only skills that were scored
  went_well   text[] not null default '{}',
  work_on     text[] not null default '{}',
  created_at  timestamptz not null default now()
);
create index on public.reviews (player_id, day desc);
-- Coach-only notes live in their own table so row security can hide them from players.
create table public.review_private (
  review_id  uuid primary key references public.reviews(id) on delete cascade,
  coach_id   uuid not null references public.coaches(id) on delete cascade,
  flags      text[] not null default '{}'
);
create table public.assessments (
  id         uuid primary key default gen_random_uuid(),
  coach_id   uuid not null references public.coaches(id) on delete cascade,
  player_id  uuid not null references public.players(id) on delete cascade,
  day        date not null default current_date,
  scores     jsonb not null,               -- {"Wall play": 3, ...}
  weights    jsonb not null,               -- weights at the time of the test
  fed        jsonb not null default '{}',  -- 10-ball counts
  pressure   jsonb not null default '{}',
  total      int  not null,
  max_total  int  not null,
  level      numeric(4,2) not null,
  weak       text,
  created_at timestamptz not null default now()
);
create table public.asks (
  id         uuid primary key default gen_random_uuid(),
  coach_id   uuid not null references public.coaches(id) on delete cascade,
  player_id  uuid not null references public.players(id) on delete cascade,
  text       text not null check (length(trim(text)) between 1 and 1000),
  status     text not null default 'open' check (status in ('open','planned')),
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------- same-coach integrity
-- Composite keys make it impossible for a coach to attach rows to another coach's players, slots or groups.
alter table public.players          add constraint players_id_coach  unique (id, coach_id);
alter table public.groups           add constraint groups_id_coach   unique (id, coach_id);
alter table public.slots            add constraint slots_id_coach    unique (id, coach_id);
alter table public.booking_requests add constraint requests_id_coach unique (id, coach_id);
alter table public.reviews          add constraint reviews_id_coach  unique (id, coach_id);
alter table public.level_history    add foreign key (player_id, coach_id) references public.players(id, coach_id) on delete cascade;
alter table public.group_members    add foreign key (player_id, coach_id) references public.players(id, coach_id) on delete cascade;
alter table public.group_members    add foreign key (group_id, coach_id)  references public.groups(id, coach_id)  on delete cascade;
alter table public.slots            add foreign key (group_id, coach_id)  references public.groups(id, coach_id)  on delete cascade;
alter table public.slots            add foreign key (booked_by, coach_id) references public.players(id, coach_id) on delete set null (booked_by);
alter table public.slot_party       add foreign key (player_id, coach_id) references public.players(id, coach_id) on delete cascade;
alter table public.slot_party       add foreign key (slot_id, coach_id)   references public.slots(id, coach_id)   on delete cascade;
alter table public.booking_requests add foreign key (player_id, coach_id) references public.players(id, coach_id) on delete cascade;
alter table public.request_party    add foreign key (player_id, coach_id) references public.players(id, coach_id) on delete cascade;
alter table public.request_party    add foreign key (request_id, coach_id) references public.booking_requests(id, coach_id) on delete cascade;
alter table public.reviews          add foreign key (player_id, coach_id) references public.players(id, coach_id) on delete cascade;
alter table public.reviews          add foreign key (group_id, coach_id)  references public.groups(id, coach_id)  on delete set null (group_id);
alter table public.reviews          add foreign key (slot_id, coach_id)   references public.slots(id, coach_id)   on delete set null (slot_id);
alter table public.review_private   add foreign key (review_id, coach_id) references public.reviews(id, coach_id) on delete cascade;
alter table public.assessments      add foreign key (player_id, coach_id) references public.players(id, coach_id) on delete cascade;
alter table public.asks             add foreign key (player_id, coach_id) references public.players(id, coach_id) on delete cascade;

-- ================================================================ helpers
-- SECURITY DEFINER so policies can use them without recursive RLS checks.
create or replace function public.my_coach_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select id from coaches where user_id = auth.uid()
$$;
create or replace function public.my_player_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select id from players where user_id = auth.uid()
$$;
-- coaches I train with, as a player
create or replace function public.my_coaches_as_player() returns setof uuid
language sql stable security definer set search_path = public as $$
  select coach_id from players where user_id = auth.uid()
$$;
create or replace function public.is_coach(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from coaches where id = c and user_id = auth.uid())
$$;
-- group ids I am a member of
create or replace function public.my_group_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select gm.group_id from group_members gm join players p on p.id = gm.player_id where p.user_id = auth.uid()
$$;
-- people from my groups (only those who allow invites)
create or replace function public.my_mates() returns setof uuid
language sql stable security definer set search_path = public as $$
  select distinct gm.player_id
  from group_members gm join players p on p.id = gm.player_id
  where gm.group_id in (select public.my_group_ids())
    and p.allow_invites
    and p.user_id is distinct from auth.uid()
$$;
create or replace function public.coach_now(c uuid) returns timestamp
language sql stable security definer set search_path = public as $$
  select (now() at time zone (select timezone from coaches where id = c))
$$;

create or replace function public.my_slot_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select s.id from slots s where s.booked_by in (select public.my_player_ids())
  union
  select sp.slot_id from slot_party sp where sp.player_id in (select public.my_player_ids())
$$;
create or replace function public.my_request_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select r.id from booking_requests r where r.player_id in (select public.my_player_ids())
  union
  select rp.request_id from request_party rp where rp.player_id in (select public.my_player_ids())
$$;

-- Players I may see as a player: myself, my group mates, and anyone in a session or request with me.
create or replace function public.can_see_player(pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select pid in (select public.my_player_ids())
      or exists (select 1 from players p where p.id = pid and public.is_coach(p.coach_id))
      or pid in (select gm.player_id from group_members gm where gm.group_id in (select public.my_group_ids()))
      or exists (select 1 from slots s left join slot_party sp on sp.slot_id = s.id
                 where (s.booked_by = pid or sp.player_id = pid)
                   and (s.booked_by in (select public.my_player_ids())
                        or exists (select 1 from slot_party x where x.slot_id = s.id and x.player_id in (select public.my_player_ids()))))
      or exists (select 1 from booking_requests r left join request_party rp on rp.request_id = r.id
                 where (r.player_id = pid or rp.player_id = pid)
                   and (r.player_id in (select public.my_player_ids())
                        or exists (select 1 from request_party x where x.request_id = r.id and x.player_id in (select public.my_player_ids()))))
$$;

-- ================================================================ row level security
alter table public.coaches          enable row level security;
alter table public.players          enable row level security;
alter table public.level_history    enable row level security;
alter table public.groups           enable row level security;
alter table public.group_members    enable row level security;
alter table public.test_skills      enable row level security;
alter table public.review_options   enable row level security;
alter table public.work_days        enable row level security;
alter table public.releases         enable row level security;
alter table public.slots            enable row level security;
alter table public.slot_party       enable row level security;
alter table public.booking_requests enable row level security;
alter table public.request_party    enable row level security;
alter table public.reviews          enable row level security;
alter table public.review_private   enable row level security;
alter table public.assessments      enable row level security;
alter table public.asks             enable row level security;

-- coaches: the coach manages their row; players can read their coach's row (name, booking rules)
create policy coach_self_read on public.coaches for select to authenticated
  using (user_id = auth.uid());
create policy coach_self_update on public.coaches for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
-- Coaches are created only with create_coach() in the SQL editor.
create policy coach_read_by_player on public.coaches for select to authenticated
  using (id in (select public.my_coaches_as_player()));

-- players: coach manages all of theirs. A player sees their own row in full; other players are
-- exposed only through the player_cards view (name + photo), never email or phone.
create policy players_coach on public.players for all to authenticated
  using (public.is_coach(coach_id)) with check (public.is_coach(coach_id));
create policy players_self_read on public.players for select to authenticated
  using (user_id = auth.uid());
create policy players_self_update on public.players for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Players may only change their own profile fields, not level/coach/email.
create or replace function public.guard_player_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- No signed-in user (account-linking triggers, SQL editor): allowed.
  if auth.uid() is null then return new; end if;
  -- Nobody in the app may attach an account to a player row; that happens only through email confirmation.
  if new.user_id is distinct from old.user_id and new.user_id is not null then
    raise exception 'Accounts are linked automatically by email.';
  end if;
  if public.is_coach(old.coach_id) then return new; end if;
  -- Players may change only these fields of their own row.
  if (to_jsonb(new) - '{name,phone,photo_path,allow_invites,notif}'::text[])
     <> (to_jsonb(old) - '{name,phone,photo_path,allow_invites,notif}'::text[]) then
    raise exception 'Only your coach can change that';
  end if;
  return new;
end $$;
create trigger guard_player_update before update on public.players
  for each row execute function public.guard_player_update();

-- coach-owned tables: coach full access
do $$
declare t text;
begin
  foreach t in array array['level_history','groups','group_members','test_skills','review_options','work_days',
                           'releases','slots','slot_party','booking_requests','request_party','reviews',
                           'review_private','assessments','asks']
  loop
    execute format('create policy %I on public.%I for all to authenticated using (public.is_coach(coach_id)) with check (public.is_coach(coach_id))', t || '_coach', t);
  end loop;
end $$;

-- player read access
create policy level_history_own on public.level_history for select to authenticated
  using (player_id in (select public.my_player_ids()));
create policy groups_member on public.groups for select to authenticated
  using (id in (select public.my_group_ids()));
create policy group_members_member on public.group_members for select to authenticated
  using (group_id in (select public.my_group_ids()));
create policy test_skills_read on public.test_skills for select to authenticated
  using (coach_id in (select public.my_coaches_as_player()));
create policy review_options_read on public.review_options for select to authenticated
  using (kind <> 'flag' and coach_id in (select public.my_coaches_as_player()));
create policy work_days_read on public.work_days for select to authenticated
  using (coach_id in (select public.my_coaches_as_player()));
create policy releases_read on public.releases for select to authenticated
  using (coach_id in (select public.my_coaches_as_player()));
create policy reviews_own on public.reviews for select to authenticated
  using (player_id in (select public.my_player_ids()));
create policy assessments_own on public.assessments for select to authenticated
  using (player_id in (select public.my_player_ids()));
create policy asks_own_read on public.asks for select to authenticated
  using (player_id in (select public.my_player_ids()));
create policy asks_own_insert on public.asks for insert to authenticated
  with check (player_id in (select public.my_player_ids()) and status = 'open'
              and coach_id = (select coach_id from public.players where id = player_id));
-- review_private: no player policy at all, so players can never read coach notes.

-- slots: open slots of my coach; slots I booked or was invited to; my groups' sessions. Never drafts.
create policy slots_player on public.slots for select to authenticated
  using (coach_id in (select public.my_coaches_as_player()) and status <> 'draft' and (
           status = 'open'
        or slots.id in (select public.my_slot_ids())
        or (kind = 'group' and group_id in (select public.my_group_ids()))));
create policy slot_party_player on public.slot_party for select to authenticated
  using (slot_id in (select public.my_slot_ids()));
create policy requests_player on public.booking_requests for select to authenticated
  using (booking_requests.id in (select public.my_request_ids()));
create policy request_party_player on public.request_party for select to authenticated
  using (request_id in (select public.my_request_ids()));

-- Name + photo of players a user is allowed to see (coach: all theirs; player: mates and session partners)
create or replace view public.player_cards with (security_invoker = false, security_barrier = true) as
  select p.id, p.coach_id, p.name, p.photo_path, p.allow_invites
  from public.players p
  where public.can_see_player(p.id);

-- ================================================================ booking logic (runs in the database)
-- Sessions that count toward a player's limits: private slots they booked or joined, plus open requests
-- they made or joined. The coach's regular group sessions don't count.
create or replace function public.count_sessions(pid uuid, d_from date, d_to date) returns int
language sql stable security definer set search_path = public as $$
  select
    (select count(*) from slots s
      where s.kind = 'private' and s.status = 'booked' and s.day between d_from and d_to
        and s.coach_id = (select coach_id from players where id = pid)
        and (s.booked_by = pid or exists (select 1 from slot_party sp where sp.slot_id = s.id and sp.player_id = pid and sp.status = 'joined')))
  + (select count(*) from booking_requests r
      where r.status = 'open' and r.day between d_from and d_to
        and r.coach_id = (select coach_id from players where id = pid)
        and (r.player_id = pid or exists (select 1 from request_party rp where rp.request_id = r.id and rp.player_id = pid and rp.status = 'joined')))
$$;

create or replace function public.check_limits(pid uuid, d date) returns void
language plpgsql stable security definer set search_path = public as $$
declare c coaches; wk_start date := d - ((extract(isodow from d)::int) - 1);
begin
  select co.* into c from coaches co join players p on p.coach_id = co.id where p.id = pid;
  if c.max_day > 0 and public.count_sessions(pid, d, d) >= c.max_day then
    raise exception 'You can have up to % session(s) a day, and that day is full for you.', c.max_day;
  end if;
  if c.max_week > 0 and public.count_sessions(pid, wk_start, wk_start + 6) >= c.max_week then
    raise exception 'You can have up to % session(s) a week, and that week is full for you.', c.max_week;
  end if;
end $$;

-- Validate a party: at most 3 others on court, only mates who allow invites.
create or replace function public.check_party(p_party uuid[], p_guests text[]) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(array_length(p_party,1),0) + coalesce(array_length(p_guests,1),0) > 3 then
    raise exception 'A padel court fits 4. Pick up to 3 others.';
  end if;
  if exists (select 1 from unnest(coalesce(p_party,'{}')) x where x is null or x not in (select public.my_mates())) then
    raise exception 'You can only invite people from your groups.';
  end if;
end $$;

create or replace function public.book_slot(p_slot uuid, p_party uuid[] default '{}', p_guests text[] default '{}')
returns void language plpgsql security definer set search_path = public as $$
declare s slots; me uuid;
begin
  select * into s from slots where id = p_slot for update;
  if not found then raise exception 'That slot no longer exists.'; end if;
  select id into me from players where user_id = auth.uid() and coach_id = s.coach_id;
  if me is null then raise exception 'You are not a player of this coach.'; end if;
  perform pg_advisory_xact_lock(hashtext(me::text));
  if s.status <> 'open' or s.kind <> 'private' then raise exception 'Sorry, someone just booked that slot.'; end if;
  if (s.day + s.start_time) <= public.coach_now(s.coach_id) then raise exception 'That slot has already started.'; end if;
  perform public.check_limits(me, s.day);
  perform public.check_party(p_party, p_guests);
  update slots set status = 'booked', booked_by = me, guests = coalesce(p_guests,'{}') where id = p_slot;
  insert into slot_party (slot_id, player_id, coach_id)
    select p_slot, x, s.coach_id from unnest(coalesce(p_party,'{}')) x;
end $$;

create or replace function public.request_session(p_coach uuid, p_day date, p_time time, p_kind text default 'private',
                                                  p_party uuid[] default '{}', p_guests text[] default '{}')
returns uuid language plpgsql security definer set search_path = public as $$
declare me players; c coaches; rid uuid; today date;
begin
  select * into me from players where user_id = auth.uid() and coach_id = p_coach;
  if me.id is null then raise exception 'You are not a player of this coach.'; end if;
  select * into c from coaches where id = p_coach;
  perform pg_advisory_xact_lock(hashtext(me.id::text));
  today := public.coach_now(me.coach_id)::date;
  if p_day <= today or p_day > today + 14 then raise exception 'Pick a day within the next two weeks.'; end if;
  if p_kind not in ('private','group') then raise exception 'Unknown session type.'; end if;
  if not exists (select 1 from work_days w where w.coach_id = p_coach and w.day = p_day)
     and today > p_day - c.cutoff_days then
    raise exception 'It''s too late to open that day. Pick another day.';
  end if;
  perform public.check_limits(me.id, p_day);
  if p_kind = 'group' then perform public.check_party(p_party, p_guests); end if;
  insert into booking_requests (coach_id, player_id, day, start_time, kind, guests)
    values (me.coach_id, me.id, p_day, p_time, p_kind, case when p_kind='group' then coalesce(p_guests,'{}') else '{}' end)
    returning id into rid;
  if p_kind = 'group' then
    insert into request_party (request_id, player_id, coach_id) select rid, x, me.coach_id from unnest(coalesce(p_party,'{}')) x;
  end if;
  return rid;
end $$;

create or replace function public.respond_invite(p_kind text, p_id uuid, p_join boolean)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid; d date;
begin
  if p_kind not in ('slot','request') then raise exception 'Unknown invitation type.'; end if;
  if p_kind = 'slot' then
    select sp.player_id, s.day into me, d from slot_party sp join slots s on s.id = sp.slot_id
      where sp.slot_id = p_id and sp.player_id in (select public.my_player_ids());
  else
    select rp.player_id, r.day into me, d from request_party rp join booking_requests r on r.id = rp.request_id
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
end $$;

-- Requests per day, so players can see how close an off day is to opening (counts only, no names).
create or replace function public.day_request_counts(p_from date, p_to date)
returns table(day date, n int) language sql stable security definer set search_path = public as $$
  select r.day, count(*)::int from booking_requests r
  where r.status = 'open' and r.day between p_from and p_to
    and (r.coach_id in (select public.my_coaches_as_player()) or public.is_coach(r.coach_id))
  group by r.day
$$;

-- Coach: open all draft slots to app players first, for the priority window.
create or replace function public.release_slots(p_coach uuid) returns int
language plpgsql security definer set search_path = public as $$
declare rid uuid; n int; c coaches;
begin
  if not public.is_coach(p_coach) then raise exception 'Not allowed.'; end if;
  select * into c from coaches where id = p_coach;
  insert into releases (coach_id, priority_until) values (p_coach, now() + make_interval(hours => c.priority_hours)) returning id into rid;
  update slots set status = 'open', release_id = rid where coach_id = p_coach and status = 'draft';
  get diagnostics n = row_count;
  if n = 0 then delete from releases where id = rid; end if;
  return n;
end $$;

-- Coach: accept requests. Creates booked slots (copying who's playing) and marks the days as work days.
create or replace function public.accept_requests(p_ids uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare r booking_requests; sid uuid; n int := 0; c coaches;
begin
  for r in select * from booking_requests where id = any(p_ids) and status = 'open' for update loop
    if not public.is_coach(r.coach_id) then raise exception 'Not allowed.'; end if;
    select * into c from coaches where id = r.coach_id;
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
    insert into slot_party (slot_id, player_id, coach_id, status)
      select sid, rp.player_id, r.coach_id, rp.status from request_party rp where rp.request_id = r.id;
    update booking_requests set status = 'accepted' where id = r.id;
    insert into work_days (coach_id, day) values (r.coach_id, r.day) on conflict do nothing;
    n := n + 1;
  end loop;
  return n;
end $$;

-- Coach: rename a level-test skill and carry its past scores over to the new name.
create or replace function public.rename_skill(p_coach uuid, p_old text, p_new text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_coach(p_coach) then raise exception 'Not allowed.'; end if;
  if length(trim(p_new)) = 0 then raise exception 'A skill needs a name.'; end if;
  update test_skills set name = p_new where coach_id = p_coach and name = p_old;
  update reviews set ratings = (ratings - p_old) || jsonb_build_object(p_new, ratings -> p_old)
    where coach_id = p_coach and ratings ? p_old;
  update assessments set
    scores   = (scores - p_old)   || jsonb_build_object(p_new, scores -> p_old),
    weights  = (weights - p_old)  || jsonb_build_object(p_new, weights -> p_old),
    fed      = case when fed ? p_old then (fed - p_old) || jsonb_build_object(p_new, fed -> p_old) else fed end,
    pressure = case when pressure ? p_old then (pressure - p_old) || jsonb_build_object(p_new, pressure -> p_old) else pressure end
    where coach_id = p_coach and scores ? p_old;
end $$;

-- ================================================================ accounts
-- Link a confirmed auth user to the coach or player row with the same email.
create or replace function public.link_auth_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.email_confirmed_at is null then return new; end if;
  update public.coaches set user_id = new.id where user_id is null and email = lower(new.email);
  update public.players set user_id = new.id where user_id is null and email = lower(new.email);
  return new;
end $$;
create trigger on_auth_user_confirmed
  after insert or update of email_confirmed_at on auth.users
  for each row execute function public.link_auth_user();

-- If the person already has a confirmed account when the coach adds them, link it right away.
create or replace function public.link_player_on_insert() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.email := lower(trim(new.email));
  if new.user_id is null then
    select id into new.user_id from auth.users where lower(email) = new.email and email_confirmed_at is not null;
  end if;
  return new;
end $$;
create trigger link_player_on_insert before insert or update of email on public.players
  for each row execute function public.link_player_on_insert();

-- Defaults for a new coach: Hassan's level test and a short starter list of review options.
create or replace function public.seed_coach_defaults(c uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into test_skills (coach_id, position, name, weight, descriptions) values
  (c,0,'Wall play',2,array['Avoids the wall, hits before it','Returns slow back-wall balls, often late','Consistent off the back wall at medium pace; struggles with double walls','Handles side and double walls; can attack off the wall','Uses the wall to control pace and direction under pressure']),
  (c,1,'Movement & positioning',2,array['Static, often in the wrong place','Moves to the ball but recovers late','Moves up and back on time; sometimes leaves gaps','Good split step and recovery; follows the ball as a pair','Always well placed, anticipates and covers space early']),
  (c,2,'Decision-making',2,array['Hits everything the same way','Some choices, mostly hits hard or random','Knows when to lob vs. drive; patient sometimes','Builds points, rarely forces bad shots','Reads the opponent and changes the plan mid-rally']),
  (c,3,'Groundstrokes',1,array['Frequent mishits, little control','Keeps the ball in at low pace','Consistent with direction at medium pace','Controls depth and pace, holds up under pressure','Precise and varied with any incoming ball']),
  (c,4,'Volleys & net play',1,array['Avoids the net or mishits volleys','Blocks slow balls back','Consistent volleys with basic direction','Volleys deep and to targets, good low volleys','Dominates the net, finishes points cleanly']),
  (c,5,'Overheads',1,array['Lets lobs go or mishits','Basic bandeja, little control','Reliable bandeja, attempts víbora','Controlled víbora; smashes when it''s on','Full range incl. smash por 3 / por 4, right choice each time']),
  (c,6,'Serve & return',1,array['Faults often, weak returns','Gets serve in, returns high','Consistent serve and return with some direction','Serve to targets; returns low and to feet','Uses serve and return to take control of the point'])
  on conflict do nothing;
  insert into review_options (coach_id, kind, label, tip, position) values
  (c,'well','Effort and focus',null,0),(c,'well','Net positioning',null,1),(c,'well','Volley consistency',null,2),(c,'well','Partner communication',null,3),
  (c,'focus','Split-step every shot','Split-step every time your opponent hits. It buys you half a second.',0),
  (c,'focus','Move up as a pair','When your partner goes up, you go up. Imagine a rope between you.',1),
  (c,'focus','Let it come off the glass','Let the ball come off the back glass and drop before you hit. Patience beats power.',2),
  (c,'focus','Lob more from the back','From the back, your best shot is usually a lob. Make them run.',3),
  (c,'flag','Ready for next group',null,0),(c,'flag','Needs more drills',null,1),(c,'flag','Follow up next session',null,2)
  on conflict do nothing;
end $$;

-- Run once in the SQL editor:  select public.create_coach('coach@email.com', 'Hassan Hamdy');
create or replace function public.create_coach(p_email text, p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid; uid uuid;
begin
  select id into uid from auth.users where lower(email) = lower(p_email) and email_confirmed_at is not null;
  insert into coaches (email, name, user_id) values (lower(p_email), p_name, uid)
    on conflict (email) do update set name = excluded.name
    returning id into cid;
  perform public.seed_coach_defaults(cid);
  return cid;
end $$;

-- ================================================================ grants (Data API does not auto-expose tables)
grant usage on schema public to authenticated;
grant select, insert, update, delete on
  public.coaches, public.players, public.level_history, public.groups, public.group_members,
  public.test_skills, public.review_options, public.work_days, public.releases, public.slots,
  public.slot_party, public.booking_requests, public.request_party, public.reviews,
  public.review_private, public.assessments, public.asks
  to authenticated;
grant select on public.player_cards to authenticated;

-- Supabase's default privileges may grant EXECUTE / table access to anon and authenticated: reset that.
revoke all on all tables in schema public from anon;
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function
  public.book_slot(uuid, uuid[], text[]),
  public.request_session(uuid, date, time, text, uuid[], text[]),
  public.respond_invite(text, uuid, boolean),
  public.day_request_counts(date, date),
  public.release_slots(uuid),
  public.accept_requests(uuid[]),
  public.rename_skill(uuid, text, text),
  public.my_coach_ids(), public.my_player_ids(), public.my_coaches_as_player(), public.is_coach(uuid),
  public.my_group_ids(), public.my_mates(), public.my_slot_ids(), public.my_request_ids(),
  public.can_see_player(uuid)   -- used by the player_cards view
  to authenticated;
-- Not granted on purpose: count_sessions, check_limits, check_party, coach_now (internal),
-- create_coach, seed_coach_defaults (SQL editor only) and the trigger functions.
-- create_coach and seed_coach_defaults are for the SQL editor only (no grant).

-- ================================================================ photo storage
insert into storage.buckets (id, name, public) values ('avatars', 'avatars', true)
  on conflict (id) do nothing;
-- Path: <coach_id>/<player_id or 'coach'>/<random>.jpg
create or replace function public.can_write_avatar(path text) returns boolean
language sql stable security definer set search_path = public as $$
  select (storage.foldername(path))[1] in (select id::text from coaches where user_id = auth.uid())
      or exists (select 1 from players p where p.user_id = auth.uid()
                 and (storage.foldername(path))[1] = p.coach_id::text and (storage.foldername(path))[2] = p.id::text)
$$;
revoke execute on function public.can_write_avatar(text) from public, anon;
grant execute on function public.can_write_avatar(text) to authenticated;
create policy avatars_write on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and public.can_write_avatar(name));
create policy avatars_update on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and public.can_write_avatar(name));
create policy avatars_delete on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and public.can_write_avatar(name));
