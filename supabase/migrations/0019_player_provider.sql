-- 0019: a player belongs to one provider (the coach picks it when adding the player) and only sees that provider's
-- places; a request for a new time can name the place and court the player wants.

-- ---------------------------------------------------------------- A. the player's provider
alter table public.players add column provider_id uuid references public.providers(id) on delete set null;
-- existing players: the coach's first active provider
update public.players pl set provider_id = (
  select pc.provider_id from provider_coaches pc join providers p on p.id = pc.provider_id
  where pc.coach_id = pl.coach_id and pc.status = 'active' order by p.name limit 1) where provider_id is null;

-- the provider must be one the coach works for (null = all of them, for a coach without providers yet)
create or replace function public.guard_player_provider() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.provider_id is not null and not exists (select 1 from provider_coaches pc where pc.coach_id = new.coach_id and pc.provider_id = new.provider_id and pc.status = 'active') then
    raise exception 'You do not coach at that provider.';
  end if;
  return new;
end $$;
create trigger guard_player_provider before insert or update of provider_id, coach_id on public.players
  for each row execute function public.guard_player_provider();
revoke execute on function public.guard_player_provider() from public, anon, authenticated;

-- a player sees the places of their own provider only (all of the coach's providers while none is set)
create or replace function public.visible_provider_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select public.my_provider_ids()
  union select provider_id from provider_coaches where coach_id in (select public.my_coach_ids())
  union select pc.provider_id from players pl join provider_coaches pc on pc.coach_id = pl.coach_id and pc.status = 'active'
        where pl.user_id = auth.uid() and (pl.provider_id is null or pl.provider_id = pc.provider_id)
$$;
create or replace function public.visible_place_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select public.my_place_ids()
  union select p.id from places p where p.provider_id in (select provider_id from provider_coaches where status = 'active' and coach_id in (select public.my_coach_ids()))
  union select p.id from places p join provider_coaches pc on pc.provider_id = p.provider_id and pc.status = 'active'
        join players pl on pl.coach_id = pc.coach_id and pl.user_id = auth.uid()
        where pl.provider_id is null or pl.provider_id = p.provider_id
$$;

-- the desk may clear a player's provider when it removes their coach (nothing else)
create or replace function public.guard_player_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if new.user_id is distinct from old.user_id and new.user_id is not null then
    raise exception 'Accounts are linked automatically by email.';
  end if;
  if public.is_coach(old.coach_id) then
    if new.own_name is distinct from old.own_name or new.photo_path is distinct from old.photo_path then
      raise exception 'Players choose their own name and photo.';
    end if;
    return new;
  end if;
  if old.provider_id is not null and new.provider_id is null and public.is_provider_admin(old.provider_id)
     and (to_jsonb(new) - 'provider_id') = (to_jsonb(old) - 'provider_id') then return new; end if;
  if (to_jsonb(new) - '{own_name,phone,photo_path,allow_invites,notif}'::text[])
     <> (to_jsonb(old) - '{own_name,phone,photo_path,allow_invites,notif}'::text[]) then
    raise exception 'Only your coach can change that';
  end if;
  return new;
end $$;

-- a coach leaving a provider: their players there lose that provider (the coach picks a new one)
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
  update players set provider_id = null where coach_id = p_coach and provider_id = p_provider;
  delete from provider_coaches where provider_id = p_provider and coach_id = p_coach;
  return n;
end $$;

-- ---------------------------------------------------------------- B. a request names a court
alter table public.booking_requests add column court_id uuid references public.courts(id) on delete set null;

-- is this court at the player's provider (or at any of the coach's providers while the player has none)?
create or replace function public.player_court_ok(p_player uuid, p_court uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from courts c join places p on p.id = c.place_id join players pl on pl.id = p_player
                 join provider_coaches pc on pc.coach_id = pl.coach_id and pc.provider_id = p.provider_id and pc.status = 'active'
                 where c.id = p_court and (pl.provider_id is null or pl.provider_id = p.provider_id))
$$;
revoke execute on function public.player_court_ok(uuid, uuid) from public, anon, authenticated;

drop function public.request_session(uuid, date, time, text, uuid[], text[], uuid, int);
create or replace function public.request_session(p_coach uuid, p_day date, p_time time, p_kind text default 'private',
                                                  p_party uuid[] default '{}', p_guests text[] default '{}',
                                                  p_slot uuid default null, p_seats int default 1, p_court uuid default null)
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
    if s.court_id is not null and not public.player_court_ok(me.id, s.court_id) then raise exception 'That session is at another provider.'; end if;
    if exists (select 1 from booking_requests r where r.slot_id = p_slot and r.status = 'open'
               and (r.player_id = me.id or exists (select 1 from request_party rp where rp.request_id = r.id and rp.player_id = me.id and rp.status <> 'declined'))) then
      raise exception 'You already requested that time, or you are in a session request for it.';
    end if;
    d := s.day; t := s.start_time; p_court := null;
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
  insert into booking_requests (coach_id, player_id, day, start_time, kind, guests, slot_id, seats, court_id)
    values (p_coach, me.id, d, t, p_kind, case when p_kind = 'group' then coalesce(p_guests,'{}') else '{}' end, p_slot, seats, p_court)
    returning id into rid;
  if p_kind = 'group' then
    insert into request_party (request_id, player_id, coach_id) select rid, x, p_coach from unnest(coalesce(p_party,'{}')) x;
    perform public.notify(p_coach, p_party, 'invite',
      public.first_name(me.id) || ' invited you to play on ' || public.when_text(d, t) || '.', 'request', rid);
  end if;
  return rid;
end $$;
revoke execute on function public.request_session(uuid, date, time, text, uuid[], text[], uuid, int, uuid) from public, anon;
grant execute on function public.request_session(uuid, date, time, text, uuid[], text[], uuid, int, uuid) to authenticated;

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
      if court is null and p_place is not null then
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
