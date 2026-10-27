-- 0010: the desk proposes moving a session (day, time, court); the coach accepts or declines; players are told after.
create table public.moves (
  id          uuid primary key default gen_random_uuid(),
  slot_id     uuid not null references public.slots(id) on delete cascade,
  coach_id    uuid not null references public.coaches(id) on delete cascade,
  to_day      date not null,
  to_time     time not null,
  to_court_id uuid references public.courts(id) on delete set null,
  status      text not null default 'open' check (status in ('open','accepted','declined','cancelled')),
  note        text,
  created_by  uuid references auth.users(id) on delete set null,
  created_at  timestamptz not null default now(),
  answered_at timestamptz
);
create unique index moves_one_open on public.moves (slot_id) where status = 'open';
alter table public.moves enable row level security;
create policy moves_desk_read  on public.moves for select to authenticated using (public.is_venue_admin());
create policy moves_coach_read on public.moves for select to authenticated using (public.is_coach(coach_id));
grant select on public.moves to authenticated;

alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('confirmed','filled','invite','invite_answer','cancelled','group_joined','group_confirmed','declined','moved'));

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
  who := public.court_busy(p_court, p_day, p_time, s.duration, s.id, null);
  if who is not null then raise exception 'That court is taken then by %.', who; end if;
  if exists (select 1 from moves where slot_id = s.id and status = 'open') then raise exception 'There is already an open move for that session.'; end if;
  insert into moves (slot_id, coach_id, to_day, to_time, to_court_id, note, created_by)
    values (s.id, s.coach_id, p_day, p_time, p_court, nullif(trim(coalesce(p_note, '')), ''), auth.uid()) returning id into mid;
  return mid;
end $$;

create or replace function public.answer_move(p_id uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = public as $$
declare m moves; s slots; c coaches; who text; ppl uuid[];
begin
  select * into m from moves where id = p_id for update;
  if m.id is null or not public.is_coach(m.coach_id) then raise exception 'Not allowed.'; end if;
  if m.status <> 'open' then raise exception 'That move was already answered.'; end if;
  if not p_accept then
    update moves set status = 'declined', answered_at = now() where id = m.id;
    return;
  end if;
  select * into s from slots where id = m.slot_id for update;
  who := public.court_busy(m.to_court_id, m.to_day, m.to_time, s.duration, s.id, null);
  if who is not null then raise exception 'That court is now taken by %. Ask the desk for another time.', who; end if;
  if m.to_court_id is null then raise exception 'That court no longer exists. Ask the desk for another one.'; end if;
  if exists (select 1 from slots x where x.coach_id = s.coach_id and x.day = m.to_day and x.id <> s.id
             and x.start_time < m.to_time + make_interval(mins => s.duration) and m.to_time < x.start_time + make_interval(mins => x.duration)) then
    raise exception 'You already have a session then.';
  end if;
  update slots set day = m.to_day, start_time = m.to_time, court_id = m.to_court_id where id = s.id;
  -- open requests for this slot move with it, and the people who asked are told
  update booking_requests set day = m.to_day, start_time = m.to_time where slot_id = s.id and status = 'open';
  perform public.notify(s.coach_id, array(select x from booking_requests r, unnest(public.request_everyone(r.id)) x where r.slot_id = s.id and r.status = 'open'),
    'moved', 'The time you requested moved to ' || public.when_text(m.to_day, m.to_time) || '. Your request moved with it.', 'slot', s.id);
  insert into work_days (coach_id, day) values (s.coach_id, m.to_day) on conflict do nothing;
  update moves set status = 'accepted', answered_at = now() where id = m.id;
  -- tell everyone in the session
  select * into c from coaches where id = s.coach_id;
  ppl := array(select player_id from slot_party where slot_id = s.id and status = 'joined');
  if s.booked_by is not null then ppl := ppl || s.booked_by; end if;
  if s.kind = 'group' and s.group_id is not null then ppl := ppl || array(select player_id from group_members where group_id = s.group_id); end if;
  perform public.notify(s.coach_id, ppl, 'moved',
    'Your session with ' || split_part(c.name, ' ', 1) || ' moved to ' || public.when_text(m.to_day, m.to_time)
      || coalesce(', ' || (select name from courts where id = m.to_court_id), '') || '.', 'slot', s.id);
end $$;

create or replace function public.cancel_move(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_venue_admin() then raise exception 'Only the desk can cancel a move.'; end if;
  update moves set status = 'cancelled', answered_at = now() where id = p_id and status = 'open';
end $$;

revoke execute on function public.propose_move(uuid, date, time, uuid, text), public.answer_move(uuid, boolean), public.cancel_move(uuid) from public, anon;
grant execute on function public.propose_move(uuid, date, time, uuid, text) to authenticated;
grant execute on function public.answer_move(uuid, boolean) to authenticated;
grant execute on function public.cancel_move(uuid) to authenticated;
do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'moves') then
    execute 'alter publication supabase_realtime add table public.moves';
  end if;
end $$;
