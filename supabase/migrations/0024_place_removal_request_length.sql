-- 0024: the main admin removes a place; a player picks how long they want to play when they request a time.

-- ---------------------------------------------------------------- A. remove a place
-- Refused while anything upcoming sits at the place, and while past sessions sit on its courts (they are history and
-- a session always has a court; rename the place instead). Finished tournaments at the place go with it,
-- past rentals are dropped, desks tied to the place lose their login.
create or replace function public.remove_place(p_place uuid) returns void
language plpgsql security definer set search_path = public as $$
declare pl places; n int; tn text;
begin
  select * into pl from places where id = p_place;
  if pl.id is null or not public.is_provider_admin(pl.provider_id) then raise exception 'Only the main admin removes places.'; end if;
  select name into tn from tournaments where place_id = p_place and status <> 'finished' limit 1;
  if tn is not null then raise exception 'The tournament "%" is still running at this place. Finish or delete it first.', tn; end if;
  select (select count(*) from slots s join courts c on c.id = s.court_id where c.place_id = p_place and (s.day + s.start_time) >= (now() at time zone pl.timezone))
       + (select count(*) from rentals r join courts c on c.id = r.court_id where c.place_id = p_place and (r.day + r.start_time) >= (now() at time zone pl.timezone)) into n;
  if n > 0 then raise exception 'This place has % upcoming sessions or rentals. Move or cancel them first.', n; end if;
  if exists (select 1 from slots s join courts c on c.id = s.court_id where c.place_id = p_place) then
    raise exception 'This place has past sessions on its courts and is kept as history. Rename it instead.';
  end if;
  delete from tournaments where place_id = p_place;
  update booking_requests set court_id = null, place_id = null where place_id = p_place or court_id in (select id from courts where place_id = p_place);
  update coaches set last_court_id = null where last_court_id in (select id from courts where place_id = p_place);
  delete from rentals where court_id in (select id from courts where place_id = p_place);
  delete from courts where place_id = p_place;
  delete from venue_admins where place_id = p_place;
  delete from places where id = p_place;
end $$;
revoke execute on function public.remove_place(uuid) from public, anon;
grant execute on function public.remove_place(uuid) to authenticated;

-- ---------------------------------------------------------------- B. a request carries its length
alter table public.booking_requests add column duration int not null default 90 check (duration in (60, 90, 120));

drop function public.request_session(uuid, date, time, text, uuid[], text[], uuid, int, uuid, uuid);
create or replace function public.request_session(p_coach uuid, p_day date, p_time time, p_kind text default 'private',
                                                  p_party uuid[] default '{}', p_guests text[] default '{}',
                                                  p_slot uuid default null, p_seats int default 1, p_court uuid default null, p_place uuid default null,
                                                  p_minutes int default 90)
returns uuid language plpgsql security definer set search_path = public as $$
declare me players; c coaches; s slots; rid uuid; today date; d date; t time; seats int; pl places; len int;
begin
  select * into me from players where user_id = auth.uid() and coach_id = p_coach;
  if me.id is null then raise exception 'You are not a player of this coach.'; end if;
  select * into c from coaches where id = p_coach;
  perform pg_advisory_xact_lock(hashtext(me.id::text));
  today := public.coach_now(p_coach)::date;
  if p_kind not in ('private','group') then raise exception 'Unknown session type.'; end if;
  if p_minutes not in (60, 90, 120) then raise exception 'A session is 60, 90 or 120 minutes.'; end if;
  if p_slot is not null then
    select * into s from slots where id = p_slot and coach_id = p_coach for update;
    if s.id is null or s.status <> 'open' or s.kind <> 'private' then raise exception 'That time is no longer offered.'; end if;
    if (s.day + s.start_time) <= public.coach_now(p_coach) then raise exception 'That time has already passed.'; end if;
    if s.court_id is not null and not public.player_court_ok(me.id, s.court_id) then raise exception 'That session is at another provider.'; end if;
    if exists (select 1 from booking_requests r where r.slot_id = p_slot and r.status = 'open'
               and (r.player_id = me.id or exists (select 1 from request_party rp where rp.request_id = r.id and rp.player_id = me.id and rp.status <> 'declined'))) then
      raise exception 'You already requested that time, or you are in a session request for it.';
    end if;
    d := s.day; t := s.start_time; p_court := null; p_place := null; len := s.duration;
  else
    d := p_day; t := p_time; len := p_minutes;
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
      if public.court_busy(p_court, d, t, len, null, null) is not null then raise exception 'That court is taken then. Pick another court or time.'; end if;
      select place_id into p_place from courts where id = p_court;
    end if;
    if p_place is not null then
      select * into pl from places where id = p_place;
      if pl.id is null or not exists (select 1 from courts ct where ct.place_id = pl.id and public.player_court_ok(me.id, ct.id)) then raise exception 'That place is not at your provider.'; end if;
      if t < pl.open_time or t::interval + make_interval(mins => len) > pl.close_time::interval then
        raise exception '% is open % to %.', pl.name, to_char(pl.open_time, 'HH24:MI'), to_char(pl.close_time, 'HH24:MI');
      end if;
      if p_court is null and not exists (select 1 from courts ct where ct.place_id = pl.id and public.court_busy(ct.id, d, t, len, null, null) is null) then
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
  insert into booking_requests (coach_id, player_id, day, start_time, kind, guests, slot_id, seats, court_id, place_id, duration)
    values (p_coach, me.id, d, t, p_kind, case when p_kind = 'group' then coalesce(p_guests,'{}') else '{}' end, p_slot, seats, p_court, p_place, len)
    returning id into rid;
  if p_kind = 'group' then
    insert into request_party (request_id, player_id, coach_id) select rid, x, p_coach from unnest(coalesce(p_party,'{}')) x;
    perform public.notify(p_coach, p_party, 'invite',
      public.first_name(me.id) || ' invited you to play on ' || public.when_text(d, t) || '.', 'request', rid);
  end if;
  return rid;
end $$;
revoke execute on function public.request_session(uuid, date, time, text, uuid[], text[], uuid, int, uuid, uuid, int) from public, anon;
grant execute on function public.request_session(uuid, date, time, text, uuid[], text[], uuid, int, uuid, uuid, int) to authenticated;

-- accepting uses the length the player asked for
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
          and public.court_busy(ct.id, r.day, r.start_time, r.duration, null, null) is null order by ct.position, ct.name limit 1;
        if court is null then raise exception 'Every court at % is taken at %.', (select name from places where id = p_place), to_char(r.start_time, 'HH24:MI'); end if;
      end if;
      if court = r.court_id and public.court_busy(court, r.day, r.start_time, r.duration, null, null) is not null then
        raise exception '% is taken at % now. Pick another court.', (select name from courts where id = court), to_char(r.start_time, 'HH24:MI');
      end if;
      insert into slots (coach_id, day, start_time, duration, kind, status, booked_by, guests, request_id, court_id)
        values (r.coach_id, r.day, r.start_time, r.duration, 'private', 'booked', r.player_id, r.guests, r.id, court)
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

