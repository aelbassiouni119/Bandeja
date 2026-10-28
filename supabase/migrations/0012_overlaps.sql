-- 0012: a coach can never be double-booked, every session sits on a court, deleting a slot tells the players,
-- and the desk cannot propose a move onto a time the coach already has.

-- ---------------------------------------------------------------- 1. one coach, one session at a time
-- Another session of this coach overlapping the interval, whatever the court. Returns its start time or null.
create or replace function public.coach_busy(p_coach uuid, p_day date, p_start time, p_duration int, p_skip_slot uuid default null)
returns time language sql stable security definer set search_path = public as $$
  select s.start_time from slots s
  where s.coach_id = p_coach and s.day = p_day and (p_skip_slot is null or s.id <> p_skip_slot)
    and s.start_time < p_start + make_interval(mins => p_duration) and p_start < s.start_time + make_interval(mins => s.duration)
  order by s.start_time limit 1
$$;
revoke execute on function public.coach_busy(uuid, date, time, int, uuid) from public, anon;
grant execute on function public.coach_busy(uuid, date, time, int, uuid) to authenticated;

create or replace function public.guard_slot_overlap() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.coach_busy(new.coach_id, new.day, new.start_time, new.duration, new.id) is not null then
    raise exception 'You already have a session then.';
  end if;
  return new;
end $$;
create trigger guard_slot_overlap before insert or update of day, start_time, duration on public.slots
  for each row execute function public.guard_slot_overlap();

-- A player asking for another time can't pick one that overlaps a session the coach already has.
create or replace function public.guard_request_overlap() returns trigger
language plpgsql security definer set search_path = public as $$
declare len int;
begin
  if new.slot_id is null then
    select slot_len into len from coaches where id = new.coach_id;
    if public.coach_busy(new.coach_id, new.day, new.start_time, coalesce(len, 60)) is not null then
      raise exception 'There is already a session at that time. If it is offered, request it from the list.';
    end if;
  end if;
  return new;
end $$;
create trigger guard_request_overlap before insert on public.booking_requests
  for each row execute function public.guard_request_overlap();

-- ---------------------------------------------------------------- 2. every session has a court
-- A slot saved without a court gets one: the coach's last court if free, else the first free court.
create or replace function public.fill_slot_court() returns trigger
language plpgsql security definer set search_path = public as $$
declare pick uuid;
begin
  if new.court_id is null then
    select c.id into pick from coaches co join courts c on c.id = co.last_court_id
      where co.id = new.coach_id and public.court_busy(c.id, new.day, new.start_time, new.duration, new.id, null) is null;
    if pick is null then
      select c.id into pick from courts c
        where public.court_busy(c.id, new.day, new.start_time, new.duration, new.id, null) is null order by c.name limit 1;
    end if;
    if pick is null then raise exception 'Every court is taken at %.', to_char(new.start_time, 'HH24:MI'); end if;
    new.court_id := pick;
  end if;
  return new;
end $$;
-- fires before guard_slot_court (triggers run in name order)
create trigger fill_slot_court before insert or update of court_id, status on public.slots
  for each row execute function public.fill_slot_court();

-- sessions added before courts existed: put them on a free court, or the first court if none is free
do $$
declare s record; pick uuid;
begin
  for s in select * from slots where court_id is null order by day, start_time loop
    select c.id into pick from courts c
      where public.court_busy(c.id, s.day, s.start_time, s.duration, s.id, null) is null order by c.name limit 1;
    if pick is null then select id into pick from courts order by name limit 1; end if;
    update slots set court_id = pick where id = s.id;
  end loop;
end $$;
alter table public.slots alter column court_id set not null;
-- a court can't be removed while sessions sit on it
alter table public.slots drop constraint if exists slots_court_id_fkey;
alter table public.slots add constraint slots_court_id_fkey foreign key (court_id) references public.courts(id) on delete restrict;

-- ---------------------------------------------------------------- 3. deleting a slot tells the players
-- Requests on a deleted offered slot are declined, not dropped.
alter table public.booking_requests drop constraint if exists booking_requests_slot_id_fkey;
alter table public.booking_requests drop constraint if exists booking_requests_slot_id_coach_id_fkey;
alter table public.booking_requests add constraint booking_requests_slot_id_fkey foreign key (slot_id) references public.slots(id) on delete set null;

create or replace function public.on_slot_delete() returns trigger
language plpgsql security definer set search_path = public as $$
declare c text; rid uuid; ppl uuid[];
begin
  if (old.day + old.start_time) < public.coach_now(old.coach_id) then return old; end if;   -- past: nothing to say
  select split_part(name, ' ', 1) into c from coaches where id = old.coach_id;
  if old.status = 'open' then
    for rid in select id from booking_requests where slot_id = old.id and status = 'open' loop
      update booking_requests set status = 'declined', decline_reason = 'coach' where id = rid;
      perform public.notify(old.coach_id, public.request_everyone(rid), 'cancelled',
        public.when_text(old.day, old.start_time) || ' is no longer offered. Pick another time.', 'request', rid);
    end loop;
  elsif old.status = 'booked' then
    ppl := array(select player_id from slot_party where slot_id = old.id and status <> 'declined');
    if old.booked_by is not null then ppl := ppl || old.booked_by; end if;
    if old.kind = 'group' and old.group_id is not null then
      ppl := ppl || array(select player_id from group_members where group_id = old.group_id);
    end if;
    perform public.notify(old.coach_id, ppl, 'cancelled',
      'Your session with ' || c || ' on ' || public.when_text(old.day, old.start_time) || ' was cancelled.', 'slot', old.id);
  end if;
  return old;
end $$;
create trigger on_slot_delete before delete on public.slots
  for each row execute function public.on_slot_delete();

-- ---------------------------------------------------------------- 4. confirming picks a free court when none is given
create or replace function public.accept_requests(p_ids uuid[], p_court uuid default null) returns int
language plpgsql security definer set search_path = public as $$
declare r booking_requests; s slots; sid uuid; n int := 0; c coaches; lost uuid; txt text; rid uuid; court uuid;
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
      -- the court: the one passed in, else fill_slot_court picks a free one
      court := p_court;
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
revoke execute on function public.accept_requests(uuid[], uuid) from public, anon;
grant execute on function public.accept_requests(uuid[], uuid) to authenticated;
do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'rentals') then
    execute 'alter publication supabase_realtime add table public.rentals';
  end if;
end $$;
revoke execute on function public.court_busy(uuid, date, time, int, uuid, uuid) from public, anon, authenticated;
revoke execute on function public.guard_slot_court() from public, anon, authenticated;
revoke execute on function public.guard_rental() from public, anon, authenticated;

-- ---------------------------------------------------------------- 5. the desk can't propose a time the coach already has
create or replace function public.propose_move(p_slot uuid, p_day date, p_time time, p_court uuid, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare s slots; who text; mid uuid;
begin
  if not public.is_venue_admin() then raise exception 'Only the desk can propose a move.'; end if;
  select * into s from slots where id = p_slot for update;
  if s.id is null then raise exception 'That session no longer exists.'; end if;
  if s.status = 'draft' then raise exception 'That slot is still a draft.'; end if;
  if p_day is null or p_time is null or p_court is null then raise exception 'Pick a day, a time and a court.'; end if;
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
