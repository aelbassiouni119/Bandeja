-- 0017: tournaments, part 1. Competitor profiles with a rating in points and a short ID, a country per provider,
-- tournaments with divisions by points, pair registration, and a generated round-robin schedule that blocks courts.
-- Scores, closing and rankings follow in 0018.

-- ---------------------------------------------------------------- A. where in the world, and who competes
alter table public.providers add column country text not null default 'CH' check (country ~ '^[A-Z]{2}$');
alter table public.providers add column city text;
create or replace function public.set_provider_region(p_provider uuid, p_country text, p_city text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_provider_admin(p_provider) then raise exception 'Only the desk can change that.'; end if;
  update providers set country = upper(trim(p_country)), city = nullif(trim(coalesce(p_city, '')), '') where id = p_provider;
end $$;

create table public.competitors (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null unique references auth.users(id) on delete cascade,
  tag            text not null unique check (tag ~ '^[A-Z]{3}-[0-9]{3}$'),
  name           text not null,
  country        text not null default 'CH' check (country ~ '^[A-Z]{2}$'),
  city           text,
  rating         numeric(7,2) not null default 1000,
  matches_played int not null default 0,
  created_at     timestamptz not null default now()
);
alter table public.competitors enable row level security;
create policy competitors_self on public.competitors for select to authenticated using (user_id = auth.uid());
grant select on public.competitors to authenticated;
-- what everyone may see of everyone: enough for partner lookup, opponents and rankings
create view public.competitor_cards with (security_invoker = false) as
  select id, tag, name, country, city, round(rating)::int as rating, matches_played from public.competitors;
revoke all on public.competitor_cards from anon;
grant select on public.competitor_cards to authenticated;

create or replace function public.my_competitor_id() returns uuid
language sql stable security definer set search_path = public as $$
  select id from competitors where user_id = auth.uid()
$$;
-- countries I belong to: my profile's, my providers' (desk), my coach's providers' (player), my own providers' (coach)
create or replace function public.my_countries() returns setof text
language sql stable security definer set search_path = public as $$
  select country from competitors where user_id = auth.uid()
  union select p.country from providers p where p.id in (select public.my_provider_ids())
  union select p.country from providers p join provider_coaches pc on pc.provider_id = p.id
        where pc.status = 'active' and (pc.coach_id in (select public.my_coach_ids()) or pc.coach_id in (select public.my_coaches_as_player()))
$$;

-- My profile, created on first use from my player row (rating from the level test) or my coach row (1000).
create or replace function public.ensure_competitor() returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid; nm text; lvl numeric; ctry text; t text; base text; n int := 0;
begin
  select id into cid from competitors where user_id = auth.uid();
  if cid is not null then return cid; end if;
  select coalesce(p.own_name, p.name), p.level, pr.country into nm, lvl, ctry
    from players p join coaches c on c.id = p.coach_id
    left join provider_coaches pc on pc.coach_id = c.id and pc.status = 'active'
    left join providers pr on pr.id = pc.provider_id
    where p.user_id = auth.uid() order by p.created_at, pc.created_at limit 1;
  if nm is null then
    select c.name, pr.country into nm, ctry from coaches c
      left join provider_coaches pc on pc.coach_id = c.id and pc.status = 'active'
      left join providers pr on pr.id = pc.provider_id
      where c.user_id = auth.uid() order by c.created_at, pc.created_at limit 1;
  end if;
  if nm is null then raise exception 'Create a player or coach account first.'; end if;
  base := upper(regexp_replace(split_part(trim(nm), ' ', 1), '[^A-Za-z]', '', 'g'));
  base := rpad(substr(base, 1, 3), 3, 'X');
  loop
    t := base || '-' || lpad((floor(random() * 1000))::int::text, 3, '0');
    exit when not exists (select 1 from competitors where tag = t);
    n := n + 1; if n > 2000 then raise exception 'Could not make an ID. Try again.'; end if;
  end loop;
  insert into competitors (user_id, tag, name, country, rating)
    values (auth.uid(), t, nm, coalesce(ctry, 'CH'), case when lvl is null then 1000 else 1000 + (lvl - 3) * 150 end)
    returning id into cid;
  return cid;
end $$;
create or replace function public.find_competitor(p_tag text) returns setof public.competitor_cards
language sql stable security definer set search_path = public as $$
  select * from competitor_cards where tag = upper(trim(p_tag))
$$;
create or replace function public.set_my_region(p_country text, p_city text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update competitors set country = upper(trim(p_country)), city = nullif(trim(coalesce(p_city, '')), '') where user_id = auth.uid();
  if not found then raise exception 'No profile yet.'; end if;
end $$;
revoke execute on function public.set_provider_region(uuid, text, text), public.my_competitor_id(), public.my_countries(), public.ensure_competitor(),
  public.find_competitor(text), public.set_my_region(text, text) from public, anon;
grant execute on function public.set_provider_region(uuid, text, text), public.my_competitor_id(), public.my_countries(), public.ensure_competitor(),
  public.find_competitor(text), public.set_my_region(text, text) to authenticated;

-- ---------------------------------------------------------------- B. tournaments
create table public.tournaments (
  id                 uuid primary key default gen_random_uuid(),
  provider_id        uuid not null references public.providers(id) on delete cascade,
  place_id           uuid not null references public.places(id) on delete cascade,
  name               text not null check (length(trim(name)) >= 2),
  days               date[] not null check (cardinality(days) >= 1),
  day_start          time not null,
  day_end            time not null check (day_end > day_start),
  court_ids          uuid[] not null check (cardinality(court_ids) >= 1),
  match_minutes      int not null default 60 check (match_minutes between 20 and 240),
  sets_best_of       int not null default 3 check (sets_best_of in (1, 3)),
  games_per_set      int not null default 6 check (games_per_set between 4 and 9),
  tiebreak           boolean not null default true,
  registration_until timestamptz not null,
  status             text not null default 'draft' check (status in ('draft','open','closed','generated','finished')),
  created_by         uuid references auth.users(id) on delete set null,
  created_at         timestamptz not null default now()
);
create table public.divisions (
  id            uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  name          text not null check (length(trim(name)) >= 1),
  position      int not null default 0,
  min_rating    int not null default 0,
  max_rating    int not null default 9999 check (max_rating >= min_rating),
  max_pairs     int not null default 4 check (max_pairs between 2 and 64)
);
create table public.entries (
  id          uuid primary key default gen_random_uuid(),
  division_id uuid not null references public.divisions(id) on delete cascade,
  p1          uuid not null references public.competitors(id) on delete cascade,
  p2          uuid not null references public.competitors(id) on delete cascade,
  status      text not null default 'pending' check (status in ('pending','accepted','declined','expired','withdrawn','dropped')),
  hold_until  timestamptz not null default now() + interval '48 hours',
  created_at  timestamptz not null default now(),
  answered_at timestamptz,
  check (p1 <> p2)
);
create index on public.entries (division_id, status);
create table public.matches (
  id            uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  division_id   uuid not null references public.divisions(id) on delete cascade,
  round         int not null,
  entry_a       uuid not null references public.entries(id) on delete cascade,
  entry_b       uuid not null references public.entries(id) on delete cascade,
  court_id      uuid not null references public.courts(id) on delete restrict,
  day           date not null,
  start_time    time not null,
  duration      int not null,
  status        text not null default 'scheduled' check (status in ('scheduled','reported','confirmed','walkover','void')),
  score         jsonb,
  winner        uuid references public.entries(id) on delete set null,
  reported_by   uuid references public.competitors(id) on delete set null,
  confirmed_by  uuid references public.competitors(id) on delete set null,
  note          text,
  created_at    timestamptz not null default now()
);
create table public.tournament_blocks (
  id            uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments(id) on delete cascade,
  match_id      uuid references public.matches(id) on delete cascade,
  court_id      uuid not null references public.courts(id) on delete cascade,
  day           date not null,
  start_time    time not null,
  duration      int not null
);
alter table public.tournaments enable row level security;
alter table public.divisions enable row level security;
alter table public.entries enable row level security;
alter table public.matches enable row level security;
alter table public.tournament_blocks enable row level security;

-- the desk of the place sees everything there; everyone in the provider's country sees published tournaments
create or replace function public.visible_tournament_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select t.id from tournaments t where t.place_id in (select public.my_place_ids())
  union
  select t.id from tournaments t join providers p on p.id = t.provider_id
   where t.status <> 'draft' and p.country in (select public.my_countries())
$$;
create or replace function public.desk_tournament_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select t.id from tournaments t where t.place_id in (select public.my_place_ids())
$$;
create policy tournaments_read on public.tournaments for select to authenticated using (id in (select public.visible_tournament_ids()));
create policy divisions_read   on public.divisions   for select to authenticated using (tournament_id in (select public.visible_tournament_ids()));
create policy entries_read     on public.entries     for select to authenticated using (
  p1 = public.my_competitor_id() or p2 = public.my_competitor_id()
  or division_id in (select d.id from divisions d where d.tournament_id in (select public.desk_tournament_ids()))
  or (status = 'accepted' and division_id in (select d.id from divisions d where d.tournament_id in (select public.visible_tournament_ids()))));
create policy matches_read     on public.matches     for select to authenticated using (tournament_id in (select public.visible_tournament_ids()));
create policy blocks_read      on public.tournament_blocks for select to authenticated using (tournament_id in (select public.visible_tournament_ids()));
grant select on public.tournaments, public.divisions, public.entries, public.matches, public.tournament_blocks to authenticated;

-- divisions come as [{"name","min","max","pairs"}]
create or replace function public.set_divisions(p_tournament uuid, p_divisions jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare d jsonb; i int := 0;
begin
  if p_divisions is null or jsonb_typeof(p_divisions) <> 'array' or jsonb_array_length(p_divisions) = 0 then raise exception 'Add at least one division.'; end if;
  delete from divisions where tournament_id = p_tournament;
  for d in select * from jsonb_array_elements(p_divisions) loop
    i := i + 1;
    insert into divisions (tournament_id, name, position, min_rating, max_rating, max_pairs)
      values (p_tournament, coalesce(d->>'name', 'Division ' || i), i, coalesce((d->>'min')::int, 0), coalesce((d->>'max')::int, 9999), coalesce((d->>'pairs')::int, 4));
  end loop;
end $$;
revoke execute on function public.set_divisions(uuid, jsonb) from public, anon, authenticated;

create or replace function public.check_tournament_shape(p_provider uuid, p_place uuid, p_days date[], p_start time, p_end time, p_courts uuid[], p_until timestamptz) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_place not in (select public.my_place_ids()) or not exists (select 1 from places where id = p_place and provider_id = p_provider) then raise exception 'Not your place.'; end if;
  if p_days is null or cardinality(p_days) = 0 then raise exception 'Pick at least one day.'; end if;
  if p_start is null or p_end is null or p_end <= p_start then raise exception 'The day must end after it starts.'; end if;
  if p_courts is null or cardinality(p_courts) = 0 then raise exception 'Pick at least one court.'; end if;
  if exists (select 1 from unnest(p_courts) c where c not in (select id from courts where place_id = p_place)) then raise exception 'Every court must be at that place.'; end if;
  if p_until is null then raise exception 'Set a registration deadline.'; end if;
end $$;
revoke execute on function public.check_tournament_shape(uuid, uuid, date[], time, time, uuid[], timestamptz) from public, anon, authenticated;

create or replace function public.create_tournament(p_provider uuid, p_place uuid, p_name text, p_days date[], p_start time, p_end time, p_courts uuid[],
  p_minutes int, p_best_of int, p_games int, p_tiebreak boolean, p_until timestamptz, p_divisions jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare tid uuid;
begin
  perform public.check_tournament_shape(p_provider, p_place, p_days, p_start, p_end, p_courts, p_until);
  insert into tournaments (provider_id, place_id, name, days, day_start, day_end, court_ids, match_minutes, sets_best_of, games_per_set, tiebreak, registration_until, created_by)
    values (p_provider, p_place, trim(p_name), (select array_agg(distinct d order by d) from unnest(p_days) d), p_start, p_end, p_courts, coalesce(p_minutes, 60), coalesce(p_best_of, 3), coalesce(p_games, 6), coalesce(p_tiebreak, true), p_until, auth.uid())
    returning id into tid;
  perform public.set_divisions(tid, p_divisions);
  return tid;
end $$;
create or replace function public.update_tournament(p_id uuid, p_name text, p_days date[], p_start time, p_end time, p_courts uuid[],
  p_minutes int, p_best_of int, p_games int, p_tiebreak boolean, p_until timestamptz, p_divisions jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare t tournaments;
begin
  select * into t from tournaments where id = p_id and place_id in (select public.my_place_ids());
  if t.id is null then raise exception 'Not your tournament.'; end if;
  if t.status <> 'draft' then raise exception 'Only a draft can be edited.'; end if;
  perform public.check_tournament_shape(t.provider_id, t.place_id, p_days, p_start, p_end, p_courts, p_until);
  update tournaments set name = trim(p_name), days = (select array_agg(distinct d order by d) from unnest(p_days) d), day_start = p_start, day_end = p_end, court_ids = p_courts,
    match_minutes = coalesce(p_minutes, 60), sets_best_of = coalesce(p_best_of, 3), games_per_set = coalesce(p_games, 6), tiebreak = coalesce(p_tiebreak, true), registration_until = p_until
    where id = p_id;
  if p_divisions is not null then perform public.set_divisions(p_id, p_divisions); end if;
end $$;
create or replace function public.publish_tournament(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t tournaments;
begin
  select * into t from tournaments where id = p_id and place_id in (select public.my_place_ids());
  if t.id is null then raise exception 'Not your tournament.'; end if;
  if t.status <> 'draft' then raise exception 'Already published.'; end if;
  if t.registration_until <= now() then raise exception 'The registration deadline is already past.'; end if;
  if t.days[1] < current_date then raise exception 'The first day is already past.'; end if;
  if not exists (select 1 from divisions where tournament_id = p_id) then raise exception 'Add at least one division.'; end if;
  update tournaments set status = 'open' where id = p_id;
end $$;
create or replace function public.close_registration(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update tournaments set status = 'closed' where id = p_id and status = 'open' and place_id in (select public.my_place_ids());
  if not found then raise exception 'Not your tournament, or registration is not open.'; end if;
end $$;
create or replace function public.delete_tournament(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from tournaments where id = p_id and status = 'draft' and place_id in (select public.my_place_ids());
  if not found then raise exception 'Only a draft can be deleted.'; end if;
end $$;
revoke execute on function public.visible_tournament_ids(), public.desk_tournament_ids(), public.create_tournament(uuid, uuid, text, date[], time, time, uuid[], int, int, int, boolean, timestamptz, jsonb),
  public.update_tournament(uuid, text, date[], time, time, uuid[], int, int, int, boolean, timestamptz, jsonb), public.publish_tournament(uuid), public.close_registration(uuid), public.delete_tournament(uuid) from public, anon;
grant execute on function public.visible_tournament_ids(), public.desk_tournament_ids(), public.create_tournament(uuid, uuid, text, date[], time, time, uuid[], int, int, int, boolean, timestamptz, jsonb),
  public.update_tournament(uuid, text, date[], time, time, uuid[], int, int, int, boolean, timestamptz, jsonb), public.publish_tournament(uuid), public.close_registration(uuid), public.delete_tournament(uuid) to authenticated;

-- ---------------------------------------------------------------- C. registering as a pair
alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('confirmed','filled','invite','invite_answer','cancelled','group_joined','group_confirmed','declined','moved',
                  'tourney_invite','tourney_answer','tourney_dropped','tourney_matches','tourney_score','tourney_result'));
alter table public.notifications drop constraint notifications_ref_kind_check;
alter table public.notifications add constraint notifications_ref_kind_check check (ref_kind in ('request','slot','tournament','entry','match'));

-- a notice to a competitor: lands in their player inbox (any of their player rows); coaches have none and see it on the tab
create or replace function public.notify_competitor(p_to uuid, p_kind text, p_text text, p_ref_kind text, p_ref uuid) returns void
language plpgsql security definer set search_path = public as $$
declare pl players;
begin
  select p.* into pl from players p join competitors c on c.user_id = p.user_id where c.id = p_to order by p.created_at limit 1;
  if pl.id is not null then
    insert into notifications (coach_id, player_id, kind, text, ref_kind, ref_id) values (pl.coach_id, pl.id, p_kind, p_text, p_ref_kind, p_ref);
  end if;
end $$;
revoke execute on function public.notify_competitor(uuid, text, text, text, uuid) from public, anon, authenticated;

-- invitations past their hold: the pair is dropped and the one who registered is told
create or replace function public.expire_entries(p_tournament uuid) returns void
language plpgsql security definer set search_path = public as $$
declare e record;
begin
  for e in select en.*, t.name as tname from entries en join divisions d on d.id = en.division_id join tournaments t on t.id = d.tournament_id
           where t.id = p_tournament and en.status = 'pending' and en.hold_until < now() loop
    update entries set status = 'expired', answered_at = now() where id = e.id;
    perform public.notify_competitor(e.p1, 'tourney_dropped', (select name from competitors where id = e.p2) || ' did not answer in time. Register again with someone else for ' || e.tname || '.', 'tournament', p_tournament);
  end loop;
end $$;

create or replace function public.register_pair(p_division uuid, p_partner_tag text) returns uuid
language plpgsql security definer set search_path = public as $$
declare me uuid; partner competitors; d divisions; t tournaments; mine competitors; eid uuid; taken int;
begin
  me := public.ensure_competitor();
  select * into mine from competitors where id = me;
  select * into d from divisions where id = p_division;
  if d.id is null then raise exception 'That division no longer exists.'; end if;
  select * into t from tournaments where id = d.tournament_id;
  if t.status <> 'open' or t.registration_until <= now() or not exists (select 1 from providers p where p.id = t.provider_id and p.country in (select public.my_countries())) then
    raise exception 'Registration is closed.';
  end if;
  perform public.expire_entries(t.id);
  select * into partner from competitors where tag = upper(trim(coalesce(p_partner_tag, '')));
  if partner.id is null then raise exception 'No player with that ID.'; end if;
  if partner.id = me then raise exception 'Pick someone else as your partner.'; end if;
  if exists (select 1 from entries e join divisions x on x.id = e.division_id where x.tournament_id = t.id and e.status in ('pending','accepted') and (e.p1 = me or e.p2 = me)) then
    raise exception 'You are already in this tournament.';
  end if;
  if exists (select 1 from entries e join divisions x on x.id = e.division_id where x.tournament_id = t.id and e.status in ('pending','accepted') and (e.p1 = partner.id or e.p2 = partner.id)) then
    raise exception '% is already in this tournament.', partner.name;
  end if;
  if mine.rating < d.min_rating then raise exception 'You need % points for %.', d.min_rating, d.name; end if;
  if partner.rating < d.min_rating then raise exception '% needs % points for %.', partner.name, d.min_rating, d.name; end if;
  if (mine.rating + partner.rating) / 2 > d.max_rating then raise exception 'Your rating is above %. Pick a higher division.', d.max_rating; end if;
  select count(*) into taken from entries where division_id = d.id and status in ('pending','accepted');
  if taken >= d.max_pairs then raise exception '% is full.', d.name; end if;
  insert into entries (division_id, p1, p2) values (d.id, me, partner.id) returning id into eid;
  perform public.notify_competitor(partner.id, 'tourney_invite', mine.name || ' wants to play ' || t.name || ' (' || d.name || ') with you. Answer within 48 hours.', 'entry', eid);
  return eid;
end $$;

create or replace function public.answer_entry(p_entry uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = public as $$
declare e entries; me uuid; t tournaments; d divisions;
begin
  me := public.ensure_competitor();
  select * into e from entries where id = p_entry;
  if e.id is null or e.p2 <> me then raise exception 'Only the invited partner can answer.'; end if;
  if e.status = 'expired' or (e.status = 'pending' and e.hold_until < now()) then
    update entries set status = 'expired', answered_at = now() where id = e.id and status = 'pending';
    raise exception 'That invitation has expired.';
  end if;
  if e.status <> 'pending' then raise exception 'That invitation was already answered.'; end if;
  select * into d from divisions where id = e.division_id; select * into t from tournaments where id = d.tournament_id;
  if t.status <> 'open' then raise exception 'Registration is closed.'; end if;
  update entries set status = case when p_accept then 'accepted' else 'declined' end, answered_at = now() where id = e.id;
  perform public.notify_competitor(e.p1, 'tourney_answer', (select name from competitors where id = me) || case when p_accept then ' is in: you play ' || t.name || ' (' || d.name || ') together.' else ' said no to ' || t.name || '. Register again with someone else.' end, 'entry', e.id);
end $$;

create or replace function public.withdraw_entry(p_entry uuid) returns void
language plpgsql security definer set search_path = public as $$
declare e entries; me uuid; tr tournaments; other uuid;
begin
  me := public.ensure_competitor();
  select * into e from entries where id = p_entry;
  if e.id is null or (e.p1 <> me and e.p2 <> me) then raise exception 'Not your entry.'; end if;
  if e.status not in ('pending','accepted') then raise exception 'That entry is no longer active.'; end if;
  select t.* into tr from tournaments t join divisions d on d.tournament_id = t.id where d.id = e.division_id;
  if tr.status not in ('open','closed') then raise exception 'The matches are already set. Ask the desk.'; end if;
  update entries set status = 'withdrawn', answered_at = now() where id = e.id;
  other := case when e.p1 = me then e.p2 else e.p1 end;
  perform public.notify_competitor(other, 'tourney_dropped', (select name from competitors where id = me) || ' withdrew your pair from ' || tr.name || '.', 'tournament', tr.id);
end $$;
revoke execute on function public.expire_entries(uuid), public.register_pair(uuid, text), public.answer_entry(uuid, boolean), public.withdraw_entry(uuid) from public, anon;
grant execute on function public.expire_entries(uuid), public.register_pair(uuid, text), public.answer_entry(uuid, boolean), public.withdraw_entry(uuid) to authenticated;

-- ---------------------------------------------------------------- D. the draw and the schedule
-- tournament matches block their court like a session or a rental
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
    union all
    select 'a tournament match'
    from tournament_blocks b
    where b.court_id = p_court and b.day = p_day
      and b.start_time < p_start + make_interval(mins => p_duration) and p_start < b.start_time + make_interval(mins => b.duration)
  ) t limit 1
$$;
create or replace view public.court_busy_times with (security_invoker = false) as
  select s.court_id, s.day, s.start_time, s.duration, 'session'::text as kind
  from public.slots s where s.day >= current_date - 1 and s.court_id in (select id from public.courts where place_id in (select public.visible_place_ids()))
  union all
  select r.court_id, r.day, r.start_time, r.duration, 'rental'
  from public.rentals r where r.day >= current_date - 1 and r.court_id in (select id from public.courts where place_id in (select public.visible_place_ids()))
  union all
  select b.court_id, b.day, b.start_time, b.duration, 'tournament'
  from public.tournament_blocks b where b.day >= current_date - 1 and b.court_id in (select id from public.courts where place_id in (select public.visible_place_ids()));

-- Round robin per division (circle method), then every match gets a day, a start time and a court.
-- Slots are walked in order (day, time, court); a slot is skipped when the court is taken by anything else,
-- and a match only goes into a time where neither pair is already playing. Divisions are interleaved round by
-- round so that every division advances at a similar pace. Refuses when the matches don't fit.
create or replace function public.generate_matches(p_tournament uuid) returns int
language plpgsql security definer set search_path = public as $$
declare t tournaments; d divisions; ids uuid[]; n int; r int; i int; home uuid; away uuid; dropped record;
        total int := 0; placed int := 0; slots int := 0; dy date; tm time; ct uuid; pick tid; k int;
begin
  select * into t from tournaments where id = p_tournament and place_id in (select public.my_place_ids()) for update;
  if t.id is null then raise exception 'Not your tournament.'; end if;
  if t.status = 'open' and t.registration_until <= now() then update tournaments set status = 'closed' where id = t.id; t.status := 'closed'; end if;
  if t.status <> 'closed' then raise exception 'Close registration first.'; end if;
  perform public.expire_entries(t.id);
  create temp table draw (division_id uuid, round int, ea uuid, eb uuid, day date, start_time time, court_id uuid) on commit drop;
  for d in select * from divisions where tournament_id = t.id order by position loop
    ids := array(select id from entries where division_id = d.id and status = 'accepted' order by created_at);
    n := cardinality(ids);
    if n < 2 then
      for dropped in select * from entries where division_id = d.id and status = 'accepted' loop
        update entries set status = 'dropped', answered_at = now() where id = dropped.id;
        perform public.notify_competitor(dropped.p1, 'tourney_dropped', d.name || ' at ' || t.name || ' did not get enough pairs and was cancelled.', 'tournament', t.id);
        perform public.notify_competitor(dropped.p2, 'tourney_dropped', d.name || ' at ' || t.name || ' did not get enough pairs and was cancelled.', 'tournament', t.id);
      end loop;
      continue;
    end if;
    if n % 2 = 1 then ids := ids || null::uuid; n := n + 1; end if;
    for r in 1..n-1 loop
      for i in 1..n/2 loop
        home := ids[i]; away := ids[n + 1 - i];
        if home is not null and away is not null then
          insert into draw (division_id, round, ea, eb) values (d.id, r, home, away); total := total + 1;
        end if;
      end loop;
      ids := ids[1:1] || ids[n:n] || ids[2:n-1];   -- rotate all but the first
    end loop;
  end loop;
  if total = 0 then raise exception 'No division has two pairs.'; end if;
  -- the slots
  foreach dy in array t.days loop
    tm := t.day_start;
    while tm::interval + make_interval(mins => t.match_minutes) <= t.day_end::interval loop
      foreach ct in array t.court_ids loop
        if public.court_busy(ct, dy, tm, t.match_minutes, null, null) is null then
          slots := slots + 1;
          -- the first unscheduled match, lowest round first, whose pairs are free at this time
          select dr.ctid into pick from draw dr
            where dr.day is null
              and not exists (select 1 from draw x where x.day = dy and x.start_time = tm and (x.ea in (dr.ea, dr.eb) or x.eb in (dr.ea, dr.eb)))
            order by dr.round, dr.division_id limit 1;
          if pick is not null then
            update draw set day = dy, start_time = tm, court_id = ct where ctid = pick;
            placed := placed + 1;
          end if;
        end if;
      end loop;
      tm := tm + make_interval(mins => t.match_minutes);
    end loop;
  end loop;
  if placed < total then
    raise exception 'Not enough court time: % matches need % slots, there is %. Add a day, a court or shorten the matches.', total, total, slots;
  end if;
  insert into matches (tournament_id, division_id, round, entry_a, entry_b, court_id, day, start_time, duration)
    select t.id, division_id, round, ea, eb, court_id, day, start_time, t.match_minutes from draw;
  insert into tournament_blocks (tournament_id, match_id, court_id, day, start_time, duration)
    select t.id, m.id, m.court_id, m.day, m.start_time, m.duration from matches m where m.tournament_id = t.id;
  update tournaments set status = 'generated' where id = t.id;
  select count(*) into k from (
    select public.notify_competitor(x, 'tourney_matches', 'Your matches for ' || t.name || ' are set. See the Tournaments tab.', 'tournament', t.id)
    from (select distinct unnest(array[e.p1, e.p2]) x from entries e join divisions dv on dv.id = e.division_id where dv.tournament_id = t.id and e.status = 'accepted') p) q;
  return total;
end $$;
revoke execute on function public.generate_matches(uuid) from public, anon;
grant execute on function public.generate_matches(uuid) to authenticated;
do $$
declare x text;
begin
  foreach x in array array['competitors','tournaments','divisions','entries','matches','tournament_blocks'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = x) then
      execute format('alter publication supabase_realtime add table public.%I', x);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------- E. review fixes
-- names of the providers, places and courts behind the tournaments I may see (their rows themselves stay private)
create or replace function public.tournament_names() returns table (kind text, id uuid, name text, parent uuid)
language sql stable security definer set search_path = public as $$
  with v as (select * from tournaments where id in (select public.visible_tournament_ids()))
  select 'provider', p.id, p.name, null::uuid from providers p where p.id in (select provider_id from v)
  union all select 'place', pl.id, pl.name, pl.provider_id from places pl where pl.id in (select place_id from v)
  union all select 'court', c.id, c.name, c.place_id from courts c where c.id in (select unnest(court_ids) from v)
$$;
-- expire what is due in the tournaments I may see; safe to call from the client on load
create or replace function public.tidy_entries() returns void
language plpgsql security definer set search_path = public as $$
declare tid uuid;
begin
  for tid in select id from tournaments where status in ('open','closed') and id in (select public.visible_tournament_ids()) loop
    perform public.expire_entries(tid);
  end loop;
end $$;
revoke execute on function public.expire_entries(uuid) from public, anon, authenticated;
revoke execute on function public.tournament_names(), public.tidy_entries() from public, anon;
grant execute on function public.tournament_names(), public.tidy_entries() to authenticated;

-- register_pair: partner must be in the provider's country; the division row is locked so a race can't overfill it
create or replace function public.register_pair(p_division uuid, p_partner_tag text) returns uuid
language plpgsql security definer set search_path = public as $$
declare me uuid; partner competitors; d divisions; t tournaments; mine competitors; eid uuid; taken int; ctry text;
begin
  me := public.ensure_competitor();
  select * into mine from competitors where id = me;
  select * into d from divisions where id = p_division for update;
  if d.id is null then raise exception 'That division no longer exists.'; end if;
  select * into t from tournaments where id = d.tournament_id;
  select country into ctry from providers where id = t.provider_id;
  if t.status <> 'open' or t.registration_until <= now() or ctry not in (select public.my_countries()) then
    raise exception 'Registration is closed.';
  end if;
  perform public.expire_entries(t.id);
  select * into partner from competitors where tag = upper(trim(coalesce(p_partner_tag, '')));
  if partner.id is null then raise exception 'No player with that ID.'; end if;
  if partner.id = me then raise exception 'Pick someone else as your partner.'; end if;
  if partner.country <> ctry then raise exception '% plays in another country.', partner.name; end if;
  if exists (select 1 from entries e join divisions x on x.id = e.division_id where x.tournament_id = t.id and e.status in ('pending','accepted') and (e.p1 = me or e.p2 = me)) then
    raise exception 'You are already in this tournament.';
  end if;
  if exists (select 1 from entries e join divisions x on x.id = e.division_id where x.tournament_id = t.id and e.status in ('pending','accepted') and (e.p1 = partner.id or e.p2 = partner.id)) then
    raise exception '% is already in this tournament.', partner.name;
  end if;
  if mine.rating < d.min_rating then raise exception 'You need % points for %.', d.min_rating, d.name; end if;
  if partner.rating < d.min_rating then raise exception '% needs % points for %.', partner.name, d.min_rating, d.name; end if;
  if (mine.rating + partner.rating) / 2 > d.max_rating then raise exception 'Your rating is above %. Pick a higher division.', d.max_rating; end if;
  select count(*) into taken from entries where division_id = d.id and status in ('pending','accepted');
  if taken >= d.max_pairs then raise exception '% is full.', d.name; end if;
  insert into entries (division_id, p1, p2) values (d.id, me, partner.id) returning id into eid;
  perform public.notify_competitor(partner.id, 'tourney_invite', mine.name || ' wants to play ' || t.name || ' (' || d.name || ') with you. Answer within 48 hours.', 'entry', eid);
  return eid;
end $$;

-- answer_entry: a late answer expires the entry for good (and tells p1) instead of raising and rolling back; the deadline counts
drop function public.answer_entry(uuid, boolean);
create or replace function public.answer_entry(p_entry uuid, p_accept boolean) returns text
language plpgsql security definer set search_path = public as $$
declare e entries; me uuid; t tournaments; d divisions;
begin
  me := public.ensure_competitor();
  select * into e from entries where id = p_entry for update;
  if e.id is null or e.p2 <> me then raise exception 'Only the invited partner can answer.'; end if;
  select * into d from divisions where id = e.division_id for update; select * into t from tournaments where id = d.tournament_id;
  if e.status = 'pending' and (e.hold_until < now() or t.status <> 'open' or t.registration_until <= now()) then
    update entries set status = 'expired', answered_at = now() where id = e.id;
    perform public.notify_competitor(e.p1, 'tourney_dropped', (select name from competitors where id = e.p2) || ' did not answer in time for ' || t.name || '. Register again with someone else.', 'tournament', t.id);
    return 'expired';
  end if;
  if e.status <> 'pending' then raise exception 'That invitation was already answered.'; end if;
  update entries set status = case when p_accept then 'accepted' else 'declined' end, answered_at = now() where id = e.id;
  perform public.notify_competitor(e.p1, 'tourney_answer', (select name from competitors where id = me) || case when p_accept then ' is in: you play ' || t.name || ' (' || d.name || ') together.' else ' said no to ' || t.name || '. Register again with someone else.' end, 'entry', e.id);
  return case when p_accept then 'accepted' else 'declined' end;
end $$;
revoke execute on function public.answer_entry(uuid, boolean) from public, anon;
grant execute on function public.answer_entry(uuid, boolean) to authenticated;

-- generation: pending invitations are dropped (with a notice), the temp table is recreated, the message is honest
create or replace function public.generate_matches(p_tournament uuid) returns int
language plpgsql security definer set search_path = public as $$
declare t tournaments; d divisions; ids uuid[]; n int; r int; i int; home uuid; away uuid; dropped record;
        total int := 0; placed int := 0; slots int := 0; dy date; tm time; ct uuid; pick tid; k int;
begin
  select * into t from tournaments where id = p_tournament and place_id in (select public.my_place_ids()) for update;
  if t.id is null then raise exception 'Not your tournament.'; end if;
  if t.status = 'open' and t.registration_until <= now() then update tournaments set status = 'closed' where id = t.id; t.status := 'closed'; end if;
  if t.status <> 'closed' then raise exception 'Close registration first.'; end if;
  perform public.expire_entries(t.id);
  for dropped in select e.* from entries e join divisions dv on dv.id = e.division_id where dv.tournament_id = t.id and e.status = 'pending' loop
    update entries set status = 'dropped', answered_at = now() where id = dropped.id;
    perform public.notify_competitor(dropped.p1, 'tourney_dropped', (select name from competitors where id = dropped.p2) || ' had not answered when the matches were set for ' || t.name || '.', 'tournament', t.id);
  end loop;
  drop table if exists draw;
  create temp table draw (division_id uuid, round int, ea uuid, eb uuid, day date, start_time time, court_id uuid) on commit drop;
  for d in select * from divisions where tournament_id = t.id order by position loop
    ids := array(select id from entries where division_id = d.id and status = 'accepted' order by created_at);
    n := cardinality(ids);
    if n < 2 then
      for dropped in select * from entries where division_id = d.id and status = 'accepted' loop
        update entries set status = 'dropped', answered_at = now() where id = dropped.id;
        perform public.notify_competitor(dropped.p1, 'tourney_dropped', d.name || ' at ' || t.name || ' did not get enough pairs and was cancelled.', 'tournament', t.id);
        perform public.notify_competitor(dropped.p2, 'tourney_dropped', d.name || ' at ' || t.name || ' did not get enough pairs and was cancelled.', 'tournament', t.id);
      end loop;
      continue;
    end if;
    if n % 2 = 1 then ids := ids || null::uuid; n := n + 1; end if;
    for r in 1..n-1 loop
      for i in 1..n/2 loop
        home := ids[i]; away := ids[n + 1 - i];
        if home is not null and away is not null then
          insert into draw (division_id, round, ea, eb) values (d.id, r, home, away); total := total + 1;
        end if;
      end loop;
      ids := ids[1:1] || ids[n:n] || ids[2:n-1];
    end loop;
  end loop;
  if total = 0 then raise exception 'No division has two pairs.'; end if;
  foreach dy in array t.days loop
    tm := t.day_start;
    while tm::interval + make_interval(mins => t.match_minutes) <= t.day_end::interval loop
      foreach ct in array t.court_ids loop
        if public.court_busy(ct, dy, tm, t.match_minutes, null, null) is null then
          slots := slots + 1;
          select dr.ctid into pick from draw dr
            where dr.day is null
              and not exists (select 1 from draw x where x.day = dy and x.start_time = tm and (x.ea in (dr.ea, dr.eb) or x.eb in (dr.ea, dr.eb)))
            order by dr.round, dr.division_id limit 1;
          if pick is not null then
            update draw set day = dy, start_time = tm, court_id = ct where ctid = pick;
            placed := placed + 1;
          end if;
        end if;
      end loop;
      tm := tm + make_interval(mins => t.match_minutes);
    end loop;
  end loop;
  if placed < total then
    if slots < total then
      raise exception 'Not enough court time: % matches need % slots, there is %. Add a day, a court or shorten the matches.', total, total, slots;
    else
      raise exception 'Not enough court time: % of % matches do not fit without a pair playing twice at once. Add time or a day.', total - placed, total;
    end if;
  end if;
  insert into matches (tournament_id, division_id, round, entry_a, entry_b, court_id, day, start_time, duration)
    select t.id, division_id, round, ea, eb, court_id, day, start_time, t.match_minutes from draw;
  insert into tournament_blocks (tournament_id, match_id, court_id, day, start_time, duration)
    select t.id, m.id, m.court_id, m.day, m.start_time, m.duration from matches m where m.tournament_id = t.id;
  update tournaments set status = 'generated' where id = t.id;
  select count(*) into k from (
    select public.notify_competitor(x, 'tourney_matches', 'Your matches for ' || t.name || ' are set. See the Tournaments tab.', 'tournament', t.id)
    from (select distinct unnest(array[e.p1, e.p2]) x from entries e join divisions dv on dv.id = e.division_id where dv.tournament_id = t.id and e.status = 'accepted') p) q;
  return total;
end $$;

-- the entries policy: one call per query, not one per row
drop policy entries_read on public.entries;
create policy entries_read on public.entries for select to authenticated using (
  p1 = (select public.my_competitor_id()) or p2 = (select public.my_competitor_id())
  or division_id in (select d.id from divisions d where d.tournament_id in (select public.desk_tournament_ids()))
  or (status = 'accepted' and division_id in (select d.id from divisions d where d.tournament_id in (select public.visible_tournament_ids()))));

-- ---------------------------------------------------------------- F. invitations never block anyone
-- An invitation only becomes binding when accepted. Until then it neither counts for the division nor stops the
-- invited player from registering with someone else or accepting another invite; whichever they take declines the rest.
-- So a division can have more pending pairs than spots, and accepting checks the room: first to accept, first in.
create or replace function public.decline_other_invites(p_tournament uuid, p_player uuid, p_keep uuid) returns void
language plpgsql security definer set search_path = public as $$
declare e record;
begin
  for e in select en.* from entries en join divisions d on d.id = en.division_id
           where d.tournament_id = p_tournament and en.status = 'pending' and en.p2 = p_player and en.id <> p_keep loop
    update entries set status = 'declined', answered_at = now() where id = e.id;
    perform public.notify_competitor(e.p1, 'tourney_answer', (select name from competitors where id = p_player) || ' is playing with someone else. Register again with another partner.', 'entry', e.id);
  end loop;
end $$;
revoke execute on function public.decline_other_invites(uuid, uuid, uuid) from public, anon, authenticated;

create or replace function public.register_pair(p_division uuid, p_partner_tag text) returns uuid
language plpgsql security definer set search_path = public as $$
declare me uuid; partner competitors; d divisions; t tournaments; mine competitors; eid uuid; taken int; ctry text;
begin
  me := public.ensure_competitor();
  select * into mine from competitors where id = me;
  select * into d from divisions where id = p_division for update;
  if d.id is null then raise exception 'That division no longer exists.'; end if;
  select * into t from tournaments where id = d.tournament_id;
  select country into ctry from providers where id = t.provider_id;
  if t.status <> 'open' or t.registration_until <= now() or ctry not in (select public.my_countries()) then
    raise exception 'Registration is closed.';
  end if;
  perform public.expire_entries(t.id);
  select * into partner from competitors where tag = upper(trim(coalesce(p_partner_tag, '')));
  if partner.id is null then raise exception 'No player with that ID.'; end if;
  if partner.id = me then raise exception 'Pick someone else as your partner.'; end if;
  if partner.country <> ctry then raise exception '% plays in another country.', partner.name; end if;
  -- what binds: an accepted pair, or a pair I registered myself and that is still waiting
  if exists (select 1 from entries e join divisions x on x.id = e.division_id where x.tournament_id = t.id
             and ((e.status = 'accepted' and (e.p1 = me or e.p2 = me)) or (e.status = 'pending' and e.p1 = me))) then
    raise exception 'You are already in this tournament.';
  end if;
  if exists (select 1 from entries e join divisions x on x.id = e.division_id where x.tournament_id = t.id
             and ((e.status = 'accepted' and (e.p1 = partner.id or e.p2 = partner.id)) or (e.status = 'pending' and e.p1 = partner.id))) then
    raise exception '% is already in this tournament.', partner.name;
  end if;
  if mine.rating < d.min_rating then raise exception 'You need % points for %.', d.min_rating, d.name; end if;
  if partner.rating < d.min_rating then raise exception '% needs % points for %.', partner.name, d.min_rating, d.name; end if;
  if (mine.rating + partner.rating) / 2 > d.max_rating then raise exception 'Your rating is above %. Pick a higher division.', d.max_rating; end if;
  select count(*) into taken from entries where division_id = d.id and status = 'accepted';
  if taken >= d.max_pairs then raise exception '% is full.', d.name; end if;
  insert into entries (division_id, p1, p2) values (d.id, me, partner.id) returning id into eid;
  perform public.decline_other_invites(t.id, me, eid);   -- my own pair beats invitations sent to me
  perform public.notify_competitor(partner.id, 'tourney_invite', mine.name || ' wants to play ' || t.name || ' (' || d.name || ') with you. Answer within 48 hours.', 'entry', eid);
  return eid;
end $$;

create or replace function public.answer_entry(p_entry uuid, p_accept boolean) returns text
language plpgsql security definer set search_path = public as $$
declare e entries; me uuid; t tournaments; d divisions; taken int;
begin
  me := public.ensure_competitor();
  select * into e from entries where id = p_entry for update;
  if e.id is null or e.p2 <> me then raise exception 'Only the invited partner can answer.'; end if;
  select * into d from divisions where id = e.division_id for update; select * into t from tournaments where id = d.tournament_id;
  if e.status = 'pending' and (e.hold_until < now() or t.status <> 'open' or t.registration_until <= now()) then
    update entries set status = 'expired', answered_at = now() where id = e.id;
    perform public.notify_competitor(e.p1, 'tourney_dropped', (select name from competitors where id = e.p2) || ' did not answer in time for ' || t.name || '. Register again with someone else.', 'tournament', t.id);
    return 'expired';
  end if;
  if e.status <> 'pending' then raise exception 'That invitation was already answered.'; end if;
  if not p_accept then
    update entries set status = 'declined', answered_at = now() where id = e.id;
    perform public.notify_competitor(e.p1, 'tourney_answer', (select name from competitors where id = me) || ' said no to ' || t.name || '. Register again with someone else.', 'entry', e.id);
    return 'declined';
  end if;
  if exists (select 1 from entries x join divisions dv on dv.id = x.division_id where dv.tournament_id = t.id and x.status = 'accepted' and (x.p1 = me or x.p2 = me)) then
    raise exception 'You are already in this tournament.';
  end if;
  select count(*) into taken from entries where division_id = d.id and status = 'accepted';
  if taken >= d.max_pairs then
    update entries set status = 'declined', answered_at = now() where id = e.id;
    perform public.notify_competitor(e.p1, 'tourney_dropped', d.name || ' at ' || t.name || ' filled up before ' || (select name from competitors where id = me) || ' answered.', 'tournament', t.id);
    return 'full';
  end if;
  update entries set status = 'accepted', answered_at = now() where id = e.id;
  perform public.decline_other_invites(t.id, me, e.id);
  -- my own waiting pair, if any, gives way to the one I just accepted
  update entries set status = 'withdrawn', answered_at = now() where p1 = me and status = 'pending' and id <> e.id
    and division_id in (select id from divisions where tournament_id = t.id);
  perform public.notify_competitor(e.p1, 'tourney_answer', (select name from competitors where id = me) || ' is in: you play ' || t.name || ' (' || d.name || ') together.', 'entry', e.id);
  return 'accepted';
end $$;
