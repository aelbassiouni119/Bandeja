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
-- internal: requester + everyone invited who hasn't declined (for bad news: cancelled, declined, filled)
create or replace function public.request_everyone(rid uuid) returns uuid[]
language sql stable security definer set search_path = public as $$
  select array(select player_id from booking_requests where id = rid
               union select player_id from request_party where request_id = rid and status <> 'declined')
$$;
-- internal: "Fri 3 Nov, 18:00"
create or replace function public.when_text(d date, t time) returns text
language sql immutable as $$ select to_char(d, 'Dy FMDD Mon') || ', ' || to_char(t, 'HH24:MI') $$;
create or replace function public.first_name(pid uuid) returns text
language sql stable security definer set search_path = public as $$ select split_part(name, ' ', 1) from players where id = pid $$;
-- open, upcoming group requests of my coach (for the Book page; the app hides full ones)
create or replace function public.open_group_request_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select r.id from booking_requests r
  where r.status = 'open' and r.kind = 'group' and r.coach_id in (select public.my_coaches_as_player())
    and (r.day + r.start_time) > public.coach_now(r.coach_id)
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
    if exists (select 1 from booking_requests r where r.slot_id = p_slot and r.status = 'open'
               and (r.player_id = me.id or exists (select 1 from request_party rp where rp.request_id = r.id and rp.player_id = me.id and rp.status <> 'declined'))) then
      raise exception 'You already requested that time, or you are in a session request for it.';
    end if;
    d := s.day; t := s.start_time;
  else
    d := p_day; t := p_time;
    if d is null or t is null then raise exception 'Pick a day and a time.'; end if;
    if d <= today or d > today + 14 then raise exception 'Pick a day within the next two weeks.'; end if;
    if not exists (select 1 from work_days w where w.coach_id = p_coach and w.day = d) and today > d - c.cutoff_days then
      raise exception 'It''s too late to open that day. Pick another day.';
    end if;
    if exists (select 1 from slots x where x.coach_id = p_coach and x.day = d and x.start_time = t) then
      raise exception 'There is already a session at that time. If it is offered, request it from the list.';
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
    array(select player_id from request_party where request_id = p_id and status <> 'declined'), 'cancelled',
    public.first_name(r.player_id) || ' cancelled the session request for ' || public.when_text(r.day, r.start_time) || '.', 'request', p_id);
end $$;

-- A player who joined (or was invited to) someone else's request steps out of it.
create or replace function public.leave_request(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r booking_requests; me uuid;
begin
  select * into r from booking_requests where id = p_id for update;
  if r.id is null or r.status <> 'open' then raise exception 'That request is no longer open.'; end if;
  select rp.player_id into me from request_party rp where rp.request_id = p_id and rp.player_id in (select public.my_player_ids()) and rp.status <> 'declined';
  if me is null then raise exception 'You are not in that request.'; end if;
  update request_party set status = 'declined' where request_id = p_id and player_id = me;
  perform public.notify(r.coach_id, array[r.player_id], 'invite_answer',
    public.first_name(me) || ' left your session request for ' || public.when_text(r.day, r.start_time) || '.', 'request', p_id);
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
  if (r.day + r.start_time) <= public.coach_now(r.coach_id) then raise exception 'That time has already passed.'; end if;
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
  perform public.notify(r.coach_id, public.request_everyone(p_id), 'declined',
    'Your coach can''t do ' || public.when_text(r.day, r.start_time) || '. Pick another time.', 'request', p_id);
end $$;

-- Coach: accept requests. Books the offered slot (or creates one on an off day), declines competing
-- requests on the same slot as 'filled', and notifies everyone involved.
create or replace function public.accept_requests(p_ids uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare r booking_requests; s slots; sid uuid; n int := 0; c coaches; lost uuid; txt text; rid uuid;
begin
  -- Lock order: slot first, then the request. Two coaches' tabs confirming different requests on the
  -- same slot then queue on the slot instead of deadlocking, and the second one gets a clear message.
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
      for lost in select id from booking_requests where slot_id = r.slot_id and status = 'open' and id <> r.id for update loop
        update booking_requests set status = 'declined', decline_reason = 'filled' where id = lost and status = 'open';
        -- people who are also in the winning request already got "confirmed"; don't tell them it's gone
        perform public.notify(r.coach_id, array(select x from unnest(public.request_everyone(lost)) x where x <> all (public.request_people(r.id))), 'filled',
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
  public.leave_request(uuid),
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
-- Internal only (no grant): notify, request_people, request_everyone, when_text, first_name, request_seats_taken, check_party,
-- check_limits, count_sessions, coach_now, create_coach, seed_coach_defaults, add_coach_admin, trigger functions.
