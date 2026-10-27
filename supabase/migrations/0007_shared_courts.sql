-- 0007: shared courts (dormant until switched on).
-- Coaches with the same court_id share one court: a time one coach has offered or booked is taken for the others,
-- and only that coach's players can request it. Coaches with court_id null (the default) are unaffected.
-- Switch on later with:  insert into courts (name) values ('Court 1') returning id;
--                        update coaches set court_id = '<id>' where email in ('a@x.ch','b@x.ch');
create table public.courts (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  created_at timestamptz not null default now()
);
alter table public.courts enable row level security;
alter table public.coaches add column court_id uuid references public.courts(id) on delete set null;

-- Name of another coach on the same court whose offered or booked slot overlaps this time, or null.
create or replace function public.court_clash(p_coach uuid, p_day date, p_start time, p_duration int, p_exclude uuid default null)
returns text language sql stable security definer set search_path = public as $$
  select o.name from slots s join coaches o on o.id = s.coach_id, coaches me
  where me.id = p_coach and me.court_id is not null and o.court_id = me.court_id and o.id <> me.id
    and s.day = p_day and s.status in ('open','booked') and (p_exclude is null or s.id <> p_exclude)
    and s.start_time < p_start + make_interval(mins => p_duration)
    and p_start < s.start_time + make_interval(mins => s.duration)
  limit 1
$$;

-- A slot may not be offered or booked over another coach's time on the same court. Drafts don't block and aren't blocked.
create or replace function public.guard_slot_court() returns trigger
language plpgsql security definer set search_path = public as $$
declare who text;
begin
  if new.status in ('open','booked') then
    who := public.court_clash(new.coach_id, new.day, new.start_time, new.duration, new.id);
    if who is not null then raise exception 'That time is taken by % on the same court.', who; end if;
  end if;
  return new;
end $$;
create trigger guard_slot_court before insert or update of status, day, start_time, duration on public.slots
  for each row execute function public.guard_slot_court();

-- A request for a time off the calendar may not overlap another coach's time on the same court.
create or replace function public.guard_request_court() returns trigger
language plpgsql security definer set search_path = public as $$
declare who text; len int;
begin
  if new.slot_id is null and new.status = 'open' then
    select slot_len into len from coaches where id = new.coach_id;
    who := public.court_clash(new.coach_id, new.day, new.start_time, len);
    if who is not null then raise exception 'That time is taken by another coach on the same court. Pick another time.'; end if;
  end if;
  return new;
end $$;
create trigger guard_request_court before insert on public.booking_requests
  for each row execute function public.guard_request_court();

-- grants: courts are read-only for signed-in users (names only); the checks run inside triggers
grant select on public.courts to authenticated;
create policy courts_read on public.courts for select to authenticated using (true);
revoke execute on function public.court_clash(uuid, date, time, int, uuid) from public, anon, authenticated;
revoke execute on function public.guard_slot_court() from public, anon, authenticated;
revoke execute on function public.guard_request_court() from public, anon, authenticated;
