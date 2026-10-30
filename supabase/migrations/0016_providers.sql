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
-- what the desk may read, by coach / court / slot. Only active coaches: an invited coach's players and
-- requests stay private until they accept (their name is visible through the coaches policy, see part B).
create or replace function public.desk_coach_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select coach_id from provider_coaches where status = 'active' and provider_id in (select public.my_provider_ids())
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
create policy coaches_desk_read       on public.coaches          for select to authenticated using (id in (select coach_id from public.provider_coaches where provider_id in (select public.my_provider_ids())));   -- invited ones too, by name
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
-- a court with upcoming sessions or rentals stays; one with past sessions is history and stays too (rename it)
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
        where ((pl is not null and c.place_id = pl)
           or (pl is null and c.place_id in (select p.id from places p join provider_coaches pc on pc.provider_id = p.provider_id where pc.coach_id = new.coach_id and pc.status = 'active')))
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

-- ---------------------------------------------------------------- E. review fixes
-- E1. A coach's session can only sit on a court of a provider they are active at (the desk's moves pass: the desk
-- only proposes its own courts, where the coach is active). Runs after fill_slot_court (name order).
create or replace function public.coach_court_ok(p_coach uuid, p_court uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from courts c join places p on p.id = c.place_id
                 join provider_coaches pc on pc.provider_id = p.provider_id
                 where c.id = p_court and pc.coach_id = p_coach and pc.status = 'active')
$$;
revoke execute on function public.coach_court_ok(uuid, uuid) from public, anon, authenticated;
create or replace function public.guard_slot_place() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.court_id is not null and (tg_op = 'INSERT' or new.court_id is distinct from old.court_id) and not public.coach_court_ok(new.coach_id, new.court_id) then
    raise exception 'That court is not at one of your providers.';
  end if;
  return new;
end $$;
create trigger guard_slot_place before insert or update of court_id on public.slots
  for each row execute function public.guard_slot_place();
revoke execute on function public.guard_slot_place() from public, anon, authenticated;

-- the hours guard: skip updates that leave the time and court alone (an old row outside new hours stays editable)
create or replace function public.guard_place_hours() returns trigger
language plpgsql security definer set search_path = public as $$
declare o time; c time; nm text;
begin
  if new.court_id is null then return new; end if;
  if tg_op = 'UPDATE' and (new.day, new.start_time, new.duration, new.court_id) is not distinct from (old.day, old.start_time, old.duration, old.court_id) then return new; end if;
  select p.open_time, p.close_time, p.name into o, c, nm from courts ct join places p on p.id = ct.place_id where ct.id = new.court_id;
  if new.start_time < o or new.start_time::interval + make_interval(mins => new.duration) > c::interval then
    raise exception '% is open % to %.', nm, to_char(o, 'HH24:MI'), to_char(c, 'HH24:MI');
  end if;
  return new;
end $$;

-- fill_slot_court: only courts at the coach's active providers; the last court first, then any other
create or replace function public.fill_slot_court() returns trigger
language plpgsql security definer set search_path = public as $$
declare pick uuid; last uuid;
begin
  if new.court_id is null then
    select last_court_id into last from coaches where id = new.coach_id;
    if last is not null and public.coach_court_ok(new.coach_id, last) and public.court_busy(last, new.day, new.start_time, new.duration, new.id, null) is null then
      pick := last;
    else
      select c.id into pick from courts c join places p on p.id = c.place_id
        where public.coach_court_ok(new.coach_id, c.id)
          and public.court_busy(c.id, new.day, new.start_time, new.duration, new.id, null) is null
        order by (p.id = (select place_id from courts where id = last)) desc, p.position, c.position, c.name limit 1;
    end if;
    if pick is null then raise exception 'Every court is taken at %.', to_char(new.start_time, 'HH24:MI'); end if;
    new.court_id := pick;
  end if;
  return new;
end $$;

-- accept_requests: a given court or place must be one of the coach's
create or replace function public.accept_requests(p_ids uuid[], p_court uuid default null, p_place uuid default null) returns int
language plpgsql security definer set search_path = public as $$
declare r booking_requests; s slots; sid uuid; n int := 0; c coaches; lost uuid; txt text; rid uuid; court uuid;
begin
  for rid in select id from booking_requests where id = any(p_ids) and status = 'open' loop
    select * into r from booking_requests where id = rid;
    if not public.is_coach(r.coach_id) then raise exception 'Not allowed.'; end if;
    select * into c from coaches where id = r.coach_id;
    if p_court is not null and not public.coach_court_ok(r.coach_id, p_court) then raise exception 'That court is not at one of your providers.'; end if;
    if p_place is not null and not exists (select 1 from places p join provider_coaches pc on pc.provider_id = p.provider_id
        where p.id = p_place and pc.coach_id = r.coach_id and pc.status = 'active') then raise exception 'That place is not one of yours.'; end if;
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

-- removing a coach also forgets a last court at that provider
create or replace function public.remove_coach_from_provider(p_provider uuid, p_coach uuid) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not public.is_provider_admin(p_provider) then raise exception 'Only the desk can remove coaches.'; end if;
  delete from slots s where s.coach_id = p_coach and (s.day + s.start_time) >= public.coach_now(p_coach)
    and s.court_id in (select c.id from courts c join places p on p.id = c.place_id where p.provider_id = p_provider);
  get diagnostics n = row_count;
  update coaches set last_court_id = null where id = p_coach
    and last_court_id in (select c.id from courts c join places p on p.id = c.place_id where p.provider_id = p_provider);
  delete from provider_coaches where provider_id = p_provider and coach_id = p_coach;
  return n;
end $$;

-- E2. An invited coach's row stays private. The desk sees pending invitations by name only.
drop policy coaches_desk_read on public.coaches;
create policy coaches_desk_read on public.coaches for select to authenticated using (id in (select public.desk_coach_ids()));
create view public.pending_coaches with (security_invoker = false) as
  select pc.provider_id, pc.coach_id, c.name, pc.created_at
  from public.provider_coaches pc join public.coaches c on c.id = pc.coach_id
  where pc.status = 'invited' and pc.provider_id in (select public.my_provider_ids());
revoke all on public.pending_coaches from anon;
grant select on public.pending_coaches to authenticated;

-- E3. ticks: a desk only hears about its own coaches
drop policy ticks_read on public.coach_ticks;
create policy ticks_read on public.coach_ticks for select to authenticated
  using (public.is_coach(coach_id) or coach_id in (select public.my_coaches_as_player()) or coach_id in (select public.desk_coach_ids()));

-- E4. deleting a place removes its place-tied admins instead of widening them to the whole provider
alter table public.venue_admins drop constraint venue_admins_place_id_fkey;
alter table public.venue_admins add constraint venue_admins_place_id_fkey foreign key (place_id) references public.places(id) on delete cascade;
revoke execute on function public.fill_slot_court() from public, anon, authenticated;
