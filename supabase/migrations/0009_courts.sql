-- 0009: courts on sessions, court rentals, and one clash rule per court.
-- Replaces the dormant per-coach-group rule from 0007: now every offered/booked session and every rental sits on a
-- court, and two things can't overlap on the same court.
insert into courts (name) select 'Court ' || g from generate_series(1, 5) g where not exists (select 1 from courts);

alter table public.slots   add column court_id uuid references public.courts(id) on delete set null;
alter table public.coaches add column last_court_id uuid references public.courts(id) on delete set null;
alter table public.coaches drop column court_id;
drop trigger if exists guard_slot_court on public.slots;
drop trigger if exists guard_request_court on public.booking_requests;
drop function if exists public.guard_slot_court();
drop function if exists public.guard_request_court();
drop function if exists public.court_clash(uuid, date, time, int, uuid);

-- ---------------------------------------------------------------- rentals (walk-in customers, booked by the desk)
create table public.rentals (
  id         uuid primary key default gen_random_uuid(),
  court_id   uuid not null references public.courts(id) on delete cascade,
  day        date not null,
  start_time time not null,
  duration   int  not null default 60 check (duration between 30 and 240),
  name       text not null check (length(trim(name)) >= 2),
  phone      text,
  paid       boolean not null default false,
  note       text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
alter table public.rentals enable row level security;
create policy rentals_desk on public.rentals for all    to authenticated using (public.is_venue_admin()) with check (public.is_venue_admin());
grant select, insert, update, delete on public.rentals to authenticated;

-- ---------------------------------------------------------------- the clash rule
-- What is on this court at this time, or null: "Hassan's session" / "a rental (Meier)". Drafts count: they are the coach's plan.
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
  ) t limit 1
$$;

create or replace function public.guard_slot_court() returns trigger
language plpgsql security definer set search_path = public as $$
declare who text;
begin
  if new.court_id is not null then
    who := public.court_busy(new.court_id, new.day, new.start_time, new.duration, new.id, null);
    if who is not null then raise exception 'That court is taken then by %.', who; end if;
  end if;
  -- remember the coach's last court for the next slot
  if new.court_id is not null and (tg_op = 'INSERT' or new.court_id is distinct from old.court_id) then
    update coaches set last_court_id = new.court_id where id = new.coach_id and last_court_id is distinct from new.court_id;
  end if;
  return new;
end $$;
create trigger guard_slot_court before insert or update of status, day, start_time, duration, court_id on public.slots
  for each row execute function public.guard_slot_court();

create or replace function public.guard_rental() returns trigger
language plpgsql security definer set search_path = public as $$
declare who text;
begin
  new.name := trim(new.name);
  if tg_op = 'INSERT' then new.created_by := auth.uid(); end if;
  who := public.court_busy(new.court_id, new.day, new.start_time, new.duration, null, new.id);
  if who is not null then raise exception 'That court is taken then by %.', who; end if;
  return new;
end $$;
create trigger guard_rental before insert or update on public.rentals
  for each row execute function public.guard_rental();

-- ---------------------------------------------------------------- confirming a request now places the session on a court
drop function public.accept_requests(uuid[]);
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
      -- the court: the one passed in, else the coach's last used court, else the first court
      court := coalesce(p_court, c.last_court_id, (select id from courts order by name limit 1));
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
