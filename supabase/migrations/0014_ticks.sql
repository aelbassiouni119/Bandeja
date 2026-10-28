-- 0014: live updates reach players too.
-- Realtime only delivers rows the subscriber may read. A player cannot read another player's request or party row,
-- so when Nora joins Marco's session, Marco heard nothing until the 2-minute poll. coach_ticks is one row per coach
-- that every player of that coach (and the desk) may read; triggers bump it on every calendar change, and the app
-- reloads on any event it hears.
create table if not exists public.coach_ticks (
  coach_id uuid primary key references public.coaches(id) on delete cascade,
  n        bigint not null default 0
);
alter table public.coach_ticks enable row level security;
drop policy if exists ticks_read on public.coach_ticks;
create policy ticks_read on public.coach_ticks for select to authenticated
  using (public.is_coach(coach_id) or coach_id in (select public.my_coaches_as_player()) or public.is_venue_admin());
grant select on public.coach_ticks to authenticated;

create or replace function public.tick_coach() returns trigger
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  cid := case when tg_op = 'DELETE' then old.coach_id else new.coach_id end;
  if cid is not null then
    insert into public.coach_ticks (coach_id, n) values (cid, 1)
    on conflict (coach_id) do update set n = public.coach_ticks.n + 1;
  end if;
  return null;
end $$;

do $$
declare t text;
begin
  foreach t in array array['slots','slot_party','booking_requests','request_party','releases','work_days','notifications','moves'] loop
    execute format('drop trigger if exists tick_%I on public.%I', t, t);
    execute format('create trigger tick_%I after insert or update or delete on public.%I for each row execute function public.tick_coach()', t, t);
  end loop;
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'coach_ticks') then
    execute 'alter publication supabase_realtime add table public.coach_ticks';
  end if;
end $$;
