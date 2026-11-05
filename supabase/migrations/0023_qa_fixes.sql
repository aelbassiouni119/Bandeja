-- 0023: fixes from the QA pass. Desks see only players and requests of their own provider; a request can name a
-- place (not only a court) and is checked against the place's hours; confirming keeps the session at the player's
-- provider; removing a coach or deleting a booked session settles its requests; renaming a skill follows paused tests;
-- a desk email cannot become a player; every test remembers how many balls were fed.

-- ---------------------------------------------------------------- A. desk reads scoped by the player's provider
drop policy players_desk_read on public.players;
create policy players_desk_read on public.players for select to authenticated using (
  coach_id in (select public.desk_coach_ids()) and (provider_id is null or provider_id in (select public.my_provider_ids())));
-- requests of those players (and the party rows of those requests)
create or replace function public.desk_player_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select id from players where coach_id in (select public.desk_coach_ids()) and (provider_id is null or provider_id in (select public.my_provider_ids()))
$$;
revoke execute on function public.desk_player_ids() from public, anon; grant execute on function public.desk_player_ids() to authenticated;
drop policy requests_desk_read on public.booking_requests;
create policy requests_desk_read on public.booking_requests for select to authenticated using (player_id in (select public.desk_player_ids()));
drop policy request_party_desk_read on public.request_party;
create policy request_party_desk_read on public.request_party for select to authenticated using (request_id in (select id from public.booking_requests where player_id in (select public.desk_player_ids())));

-- ---------------------------------------------------------------- B. a request names a place, within its hours
alter table public.booking_requests add column place_id uuid references public.places(id) on delete set null;
drop function public.request_session(uuid, date, time, text, uuid[], text[], uuid, int, uuid);
create or replace function public.request_session(p_coach uuid, p_day date, p_time time, p_kind text default 'private',
                                                  p_party uuid[] default '{}', p_guests text[] default '{}',
                                                  p_slot uuid default null, p_seats int default 1, p_court uuid default null, p_place uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare me players; c coaches; s slots; rid uuid; today date; d date; t time; seats int; pl places;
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
    if s.court_id is not null and not public.player_court_ok(me.id, s.court_id) then raise exception 'That session is at another provider.'; end if;
    if exists (select 1 from booking_requests r where r.slot_id = p_slot and r.status = 'open'
               and (r.player_id = me.id or exists (select 1 from request_party rp where rp.request_id = r.id and rp.player_id = me.id and rp.status <> 'declined'))) then
      raise exception 'You already requested that time, or you are in a session request for it.';
    end if;
    d := s.day; t := s.start_time; p_court := null; p_place := null;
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
    if p_court is not null then
      if not public.player_court_ok(me.id, p_court) then raise exception 'That court is not at your provider.'; end if;
      if public.court_busy(p_court, d, t, c.slot_len, null, null) is not null then raise exception 'That court is taken then. Pick another court or time.'; end if;
      select place_id into p_place from courts where id = p_court;
    end if;
    if p_place is not null then
      select * into pl from places where id = p_place;
      if pl.id is null or not exists (select 1 from courts ct where ct.place_id = pl.id and public.player_court_ok(me.id, ct.id)) then raise exception 'That place is not at your provider.'; end if;
      if t < pl.open_time or t::interval + make_interval(mins => c.slot_len) > pl.close_time::interval then
        raise exception '% is open % to %.', pl.name, to_char(pl.open_time, 'HH24:MI'), to_char(pl.close_time, 'HH24:MI');
      end if;
      if p_court is null and not exists (select 1 from courts ct where ct.place_id = pl.id and public.court_busy(ct.id, d, t, c.slot_len, null, null) is null) then
        raise exception 'Every court at % is taken then. Pick another time.', pl.name;
      end if;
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
  insert into booking_requests (coach_id, player_id, day, start_time, kind, guests, slot_id, seats, court_id, place_id)
    values (p_coach, me.id, d, t, p_kind, case when p_kind = 'group' then coalesce(p_guests,'{}') else '{}' end, p_slot, seats, p_court, p_place)
    returning id into rid;
  if p_kind = 'group' then
    insert into request_party (request_id, player_id, coach_id) select rid, x, p_coach from unnest(coalesce(p_party,'{}')) x;
    perform public.notify(p_coach, p_party, 'invite',
      public.first_name(me.id) || ' invited you to play on ' || public.when_text(d, t) || '.', 'request', rid);
  end if;
  return rid;
end $$;
revoke execute on function public.request_session(uuid, date, time, text, uuid[], text[], uuid, int, uuid, uuid) from public, anon;
grant execute on function public.request_session(uuid, date, time, text, uuid[], text[], uuid, int, uuid, uuid) to authenticated;

-- accepting: the court the player asked for is used unless the coach picks another court or place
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
    -- the session must be at the player's own provider
    if p_court is not null and not public.player_court_ok(r.player_id, p_court) then
      raise exception '% does not train at that place.', public.first_name(r.player_id);
    end if;
    if p_place is not null and not exists (select 1 from courts ct where ct.place_id = p_place and public.player_court_ok(r.player_id, ct.id)) then
      raise exception '% does not train at that place.', public.first_name(r.player_id);
    end if;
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
      court := coalesce(p_court, case when p_place is null then r.court_id end);
      -- nothing named: a place of the player's provider, the coach's usual one first
      if court is null and coalesce(p_place, r.place_id) is null and (select provider_id from players where id = r.player_id) is not null then
        select pl.id into p_place from places pl
          where pl.provider_id = (select provider_id from players where id = r.player_id)
            and exists (select 1 from courts ct where ct.place_id = pl.id and public.coach_court_ok(r.coach_id, ct.id))
          order by (pl.id = (select place_id from courts where id = c.last_court_id)) desc, pl.position, pl.name limit 1;
        if p_place is null then raise exception '% trains at a provider you no longer work for.', public.first_name(r.player_id); end if;
      end if;
      if court is null and coalesce(p_place, r.place_id) is not null then
        p_place := coalesce(p_place, r.place_id);
        select ct.id into court from courts ct where ct.place_id = p_place
          and public.court_busy(ct.id, r.day, r.start_time, c.slot_len, null, null) is null order by ct.position, ct.name limit 1;
        if court is null then raise exception 'Every court at % is taken at %.', (select name from places where id = p_place), to_char(r.start_time, 'HH24:MI'); end if;
      end if;
      if court = r.court_id and public.court_busy(court, r.day, r.start_time, c.slot_len, null, null) is not null then
        raise exception '% is taken at % now. Pick another court.', (select name from courts where id = court), to_char(r.start_time, 'HH24:MI');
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

-- ---------------------------------------------------------------- C. a booked session that disappears settles its request
create or replace function public.on_slot_delete() returns trigger
language plpgsql security definer set search_path = public as $$
declare rid uuid; ppl uuid[]; c text;
begin
  select split_part(name, ' ', 1) into c from coaches where id = old.coach_id;
  if old.status = 'open' then
    for rid in select id from booking_requests where slot_id = old.id and status = 'open' loop
      update booking_requests set status = 'declined', decline_reason = 'coach' where id = rid;
      perform public.notify(old.coach_id, public.request_everyone(rid), 'cancelled',
        public.when_text(old.day, old.start_time) || ' is no longer offered. Pick another time.', 'request', rid);
    end loop;
  elsif old.status = 'booked' then
    if old.request_id is not null then update booking_requests set status = 'cancelled' where id = old.request_id and status = 'accepted'; end if;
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

-- removing a coach from a provider also declines the open requests of their players there
create or replace function public.remove_coach_from_provider(p_provider uuid, p_coach uuid) returns int
language plpgsql security definer set search_path = public as $$
declare n int; rid uuid;
begin
  if not public.is_provider_admin(p_provider) then raise exception 'Only the desk can remove coaches.'; end if;
  delete from slots s where s.coach_id = p_coach and (s.day + s.start_time) >= public.coach_now(p_coach)
    and s.court_id in (select c.id from courts c join places p on p.id = c.place_id where p.provider_id = p_provider);
  get diagnostics n = row_count;
  for rid in select r.id from booking_requests r join players pl on pl.id = r.player_id
             where r.coach_id = p_coach and r.status = 'open' and r.slot_id is null and pl.provider_id = p_provider loop
    update booking_requests set status = 'declined', decline_reason = 'coach' where id = rid;
    perform public.notify(p_coach, public.request_everyone(rid), 'cancelled', 'Your coach no longer works at ' || (select name from providers where id = p_provider) || '. Pick another time once they have a new place.', 'request', rid);
  end loop;
  update coaches set last_court_id = null where id = p_coach
    and last_court_id in (select c.id from courts c join places p on p.id = c.place_id where p.provider_id = p_provider);
  update players set provider_id = null where coach_id = p_coach and provider_id = p_provider;
  delete from provider_coaches where provider_id = p_provider and coach_id = p_coach;
  return n;
end $$;

-- ---------------------------------------------------------------- D. a walkover notice names the winners
create or replace function public.set_score(p_match uuid, p_status text, p_score jsonb default null, p_winner uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare m matches; t tournaments; side text; w uuid; x record; what text;
begin
  select m0.* into m from matches m0 join tournaments t0 on t0.id = m0.tournament_id where m0.id = p_match and t0.place_id in (select public.my_place_ids()) for update of m0;
  if m.id is null then raise exception 'Not your tournament.'; end if;
  select * into t from tournaments where id = m.tournament_id;
  if t.status <> 'generated' then raise exception 'That tournament is closed.'; end if;
  if p_status = 'confirmed' then
    side := public.check_score(t.sets_best_of, t.games_per_set, t.tiebreak, p_score);
    w := case when side = 'a' then m.entry_a else m.entry_b end;
    what := public.score_text(p_score);
  elsif p_status = 'walkover' then
    if p_winner is null or p_winner not in (m.entry_a, m.entry_b) then raise exception 'A walkover needs the pair that gets the win.'; end if;
    w := p_winner; p_score := null;
    select 'walkover, win for ' || split_part(c1.name, ' ', 1) || ' & ' || split_part(c2.name, ' ', 1) into what
      from entries e join competitors c1 on c1.id = e.p1 join competitors c2 on c2.id = e.p2 where e.id = w;
  elsif p_status = 'void' then
    w := null; p_score := null; what := 'void, it does not count';
  else
    raise exception 'Status must be confirmed, walkover or void.';
  end if;
  update matches set status = p_status, score = p_score, winner = w, reported_by = null, confirmed_by = null, note = null where id = m.id;
  for x in select unnest(array[e.p1, e.p2]) as cid from entries e where e.id in (m.entry_a, m.entry_b) loop
    perform public.notify_competitor(x.cid, 'tourney_score', 'The desk set your match at ' || t.name || ': ' || what || '.', 'match', m.id);
  end loop;
end $$;

-- ---------------------------------------------------------------- E. level test: skill rename follows drafts; balls per test
alter table public.assessments add column balls int not null default 10;
alter table public.test_drafts add column balls int not null default 10;
create or replace function public.rename_skill(p_coach uuid, p_old text, p_new text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_coach(p_coach) then raise exception 'Not allowed.'; end if;
  if length(trim(p_new)) = 0 then raise exception 'A skill needs a name.'; end if;
  update test_skills set name = p_new where coach_id = p_coach and name = p_old;
  update reviews set ratings = (ratings - p_old) || jsonb_build_object(p_new, ratings -> p_old)
    where coach_id = p_coach and ratings ? p_old;
  update assessments set
    scores        = (scores - p_old)   || jsonb_build_object(p_new, scores -> p_old),
    weights       = (weights - p_old)  || jsonb_build_object(p_new, weights -> p_old),
    fed           = case when fed ? p_old then (fed - p_old) || jsonb_build_object(p_new, fed -> p_old) else fed end,
    pressure      = case when pressure ? p_old then (pressure - p_old) || jsonb_build_object(p_new, pressure -> p_old) else pressure end,
    fed_quality   = case when fed_quality ? p_old then (fed_quality - p_old) || jsonb_build_object(p_new, fed_quality -> p_old) else fed_quality end,
    pressure_quality = case when pressure_quality ? p_old then (pressure_quality - p_old) || jsonb_build_object(p_new, pressure_quality -> p_old) else pressure_quality end
    where coach_id = p_coach and scores ? p_old;
  update test_drafts set
    scores        = case when scores ? p_old then (scores - p_old) || jsonb_build_object(p_new, scores -> p_old) else scores end,
    fed           = case when fed ? p_old then (fed - p_old) || jsonb_build_object(p_new, fed -> p_old) else fed end,
    pressure      = case when pressure ? p_old then (pressure - p_old) || jsonb_build_object(p_new, pressure -> p_old) else pressure end,
    fed_quality   = case when fed_quality ? p_old then (fed_quality - p_old) || jsonb_build_object(p_new, fed_quality -> p_old) else fed_quality end,
    pressure_quality = case when pressure_quality ? p_old then (pressure_quality - p_old) || jsonb_build_object(p_new, pressure_quality -> p_old) else pressure_quality end
    where coach_id = p_coach;
end $$;

-- ---------------------------------------------------------------- F. player cards: only players of my own provider
create or replace function public.can_see_player(pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select pid in (select public.my_player_ids())
      or exists (select 1 from players p where p.id = pid and public.is_coach(p.coach_id))
      -- players of my coach who allow invites, at my own provider (or while either of us has none)
      or exists (select 1 from players p join players me on me.coach_id = p.coach_id and me.user_id = auth.uid()
                 where p.id = pid and p.allow_invites and (p.provider_id is null or me.provider_id is null or p.provider_id = me.provider_id))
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

-- ---------------------------------------------------------------- G. a desk email is desk only
-- The desk signs in with the provider's address and runs the place; a desk person who wants to play makes a player
-- account with their personal email. Existing rows are left alone; new ones are refused both ways.
create or replace function public.guard_player_email() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.email := lower(trim(new.email));
  if exists (select 1 from coaches where email = new.email) then raise exception 'That email belongs to a coach.'; end if;
  if exists (select 1 from venue_admins where email = new.email) then raise exception 'That email belongs to the desk. Use a personal email for a player account.'; end if;
  if exists (select 1 from players where email = new.email and coach_id <> new.coach_id and id <> new.id) then
    raise exception 'That player already has a coach.';
  end if;
  return new;
end $$;
create or replace function public.add_venue_admin(p_email text, p_provider text default null, p_place text default null) returns void
language plpgsql security definer set search_path = public as $$
declare pid uuid; plid uuid; em text;
begin
  em := lower(trim(p_email));
  if exists (select 1 from coaches where email = em) then raise exception 'That email belongs to a coach. One email is one role.'; end if;
  if exists (select 1 from players where email = em) then raise exception 'That email belongs to a player. One email is one role.'; end if;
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
  insert into venue_admins (email, provider_id, place_id) values (em, pid, plid)
    on conflict (email) do update set provider_id = excluded.provider_id, place_id = excluded.place_id;
end $$;

-- ---------------------------------------------------------------- H. a coach may be another coach's player
-- Added by that coach with the same email, they get both views: their own coach side and a player side with the
-- coach who added them (or with themselves, to try the player side).
create or replace function public.guard_player_email() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.email := lower(trim(new.email));
  if exists (select 1 from venue_admins where email = new.email) then raise exception 'That email belongs to the desk. Use a personal email for a player account.'; end if;
  if exists (select 1 from players where email = new.email and coach_id <> new.coach_id and id <> new.id) then
    raise exception 'That player already has a coach.';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------- I. second review round
-- group partners: only players of my own provider
create or replace function public.my_mates() returns setof uuid
language sql stable security definer set search_path = public as $$
  select p.id from players p join players me on me.coach_id = p.coach_id and me.user_id = auth.uid()
  where p.allow_invites and p.user_id is distinct from auth.uid()
    and (p.provider_id is null or me.provider_id is null or p.provider_id = me.provider_id)
$$;

-- a court in a running tournament stays
create or replace function public.remove_court(p_court uuid) returns void
language plpgsql security definer set search_path = public as $$
declare n int; tz text; tn text;
begin
  if p_court not in (select public.desk_court_ids()) then raise exception 'Not your place.'; end if;
  select name into tn from tournaments where p_court = any(court_ids) and status <> 'finished' limit 1;
  if tn is not null then raise exception 'That court is part of the tournament "%". Edit the tournament first.', tn; end if;
  select pl.timezone into tz from courts c join places pl on pl.id = c.place_id where c.id = p_court;
  select (select count(*) from slots s where s.court_id = p_court and (s.day + s.start_time) >= (now() at time zone tz))
       + (select count(*) from rentals r where r.court_id = p_court and (r.day + r.start_time) >= (now() at time zone tz)) into n;
  if n > 0 then raise exception 'That court has % upcoming sessions or rentals. Move them first.', n; end if;
  if exists (select 1 from slots where court_id = p_court) then raise exception 'That court has past sessions on it and cannot be removed. Rename it instead.'; end if;
  delete from rentals where court_id = p_court;
  delete from courts where id = p_court;
end $$;

-- new hours must still hold every upcoming session and rental
create or replace function public.set_place_hours(p_place uuid, p_open time, p_close time) returns void
language plpgsql security definer set search_path = public as $$
declare n int; tz text;
begin
  if p_place not in (select public.my_place_ids()) then raise exception 'Not your place.'; end if;
  if p_open is null or p_close is null or p_open >= p_close then raise exception 'Opening time must be before closing time.'; end if;
  select timezone into tz from places where id = p_place;
  select (select count(*) from slots s join courts c on c.id = s.court_id where c.place_id = p_place and (s.day + s.start_time) >= (now() at time zone tz)
            and (s.start_time < p_open or s.start_time::interval + make_interval(mins => s.duration) > p_close::interval))
       + (select count(*) from rentals r join courts c on c.id = r.court_id where c.place_id = p_place and (r.day + r.start_time) >= (now() at time zone tz)
            and (r.start_time < p_open or r.start_time::interval + make_interval(mins => r.duration) > p_close::interval)) into n;
  if n > 0 then raise exception '% upcoming session(s) or rental(s) would fall outside those hours. Move them first.', n; end if;
  update places set open_time = p_open, close_time = p_close where id = p_place;
end $$;

-- level bands must rise
create or replace function public.guard_coach_bands() returns trigger
language plpgsql as $$
declare i int;
begin
  if cardinality(new.bands) <> 7 then raise exception 'Seven level bands are needed.'; end if;
  for i in 2..7 loop
    if new.bands[i] <= new.bands[i-1] then raise exception 'Level % must start above level %.', i, i - 1; end if;
  end loop;
  if new.wa_template is not null and position('{slots}' in new.wa_template) = 0 then raise exception 'The WhatsApp message needs {slots} where the times go.'; end if;
  return new;
end $$;
drop trigger if exists guard_coach_bands on public.coaches;
create trigger guard_coach_bands before insert or update of bands, wa_template on public.coaches for each row execute function public.guard_coach_bands();

-- removing a coach keeps the players' provider (they see nothing there until the coach picks a new one, never another provider's data)
create or replace function public.remove_coach_from_provider(p_provider uuid, p_coach uuid) returns int
language plpgsql security definer set search_path = public as $$
declare n int; rid uuid;
begin
  if not public.is_provider_admin(p_provider) then raise exception 'Only the desk can remove coaches.'; end if;
  delete from slots s where s.coach_id = p_coach and (s.day + s.start_time) >= public.coach_now(p_coach)
    and s.court_id in (select c.id from courts c join places p on p.id = c.place_id where p.provider_id = p_provider);
  get diagnostics n = row_count;
  for rid in select r.id from booking_requests r join players pl on pl.id = r.player_id
             where r.coach_id = p_coach and r.status = 'open' and r.slot_id is null and pl.provider_id = p_provider loop
    update booking_requests set status = 'declined', decline_reason = 'coach' where id = rid;
    perform public.notify(p_coach, public.request_everyone(rid), 'cancelled', 'Your coach no longer works at ' || (select name from providers where id = p_provider) || '. Pick another time once they have a new place.', 'request', rid);
  end loop;
  update coaches set last_court_id = null where id = p_coach
    and last_court_id in (select c.id from courts c join places p on p.id = c.place_id where p.provider_id = p_provider);
  delete from provider_coaches where provider_id = p_provider and coach_id = p_coach;
  return n;
end $$;
