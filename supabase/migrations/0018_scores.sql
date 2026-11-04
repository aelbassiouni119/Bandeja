-- 0018: tournaments, part 2. Players report and confirm scores (a dispute goes to the desk), the desk sets a score,
-- a walkover or a void, closing a tournament moves everyone's points by doubles Elo, and rankings per country.

-- ---------------------------------------------------------------- A. scores
create or replace function public.score_text(p_score jsonb) returns text
language sql immutable as $$
  select string_agg((s->>0) || '-' || (s->>1), ' ' order by o) from jsonb_array_elements(coalesce(p_score, '[]'::jsonb)) with ordinality as x(s, o)
$$;

-- Checks a score against the tournament format and says who won: 'a' or 'b'. A deciding third set may be a super
-- tie-break (first to 10, two clear).
create or replace function public.check_score(p_best_of int, p_games int, p_tiebreak boolean, p_score jsonb) returns text
language plpgsql immutable as $$
declare n int; i int; a int; b int; hi int; lo int; wa int := 0; wb int := 0; s jsonb; ok boolean;
begin
  if p_score is null or jsonb_typeof(p_score) <> 'array' then raise exception 'A score needs sets like [[6,4],[6,3]].'; end if;
  n := jsonb_array_length(p_score);
  if p_best_of = 1 and n <> 1 then raise exception 'Best of 1 has one set.'; end if;
  if p_best_of = 3 and n not in (2, 3) then raise exception 'Best of 3 has two or three sets.'; end if;
  for i in 0..n-1 loop
    s := p_score->i;
    if jsonb_typeof(s) <> 'array' or jsonb_array_length(s) <> 2 or (s->>0) !~ '^[0-9]{1,2}$' or (s->>1) !~ '^[0-9]{1,2}$' then
      raise exception 'A score needs sets like [[6,4],[6,3]].';
    end if;
    a := (s->>0)::int; b := (s->>1)::int;
    hi := greatest(a, b); lo := least(a, b);
    -- a normal set: to p_games with two clear; p_games+1 to p_games-1; with the tie-break p_games+1 to p_games;
    -- without the tie-break an advantage set goes on by two; a deciding third set may be a super tie-break to 10
    ok := a <> b and (
      (hi = p_games and hi - lo >= 2)
      or (hi = p_games + 1 and lo = p_games - 1)
      or (hi = p_games + 1 and lo = p_games and p_tiebreak)
      or (hi > p_games + 1 and hi - lo = 2 and not p_tiebreak)
      or (i = 2 and (hi = 10 and hi - lo >= 2 or hi > 10 and hi - lo = 2)));
    if not ok then
      if p_tiebreak then raise exception 'Set %: a set ends at % games with two clear, or %-% with the tie-break.', i + 1, p_games, p_games + 1, p_games;
      else raise exception 'Set %: a set ends at % games with two clear, or goes on until one pair is two games ahead.', i + 1, p_games; end if;
    end if;
    if i = 2 and wa <> wb then raise exception 'The match ended after two sets.'; end if;
    if a > b then wa := wa + 1; else wb := wb + 1; end if;
  end loop;
  if p_best_of = 3 and greatest(wa, wb) < 2 then raise exception 'Nobody won two sets.'; end if;
  return case when wa > wb then 'a' else 'b' end;
end $$;
revoke execute on function public.score_text(jsonb), public.check_score(int, int, boolean, jsonb) from public, anon, authenticated;

-- my entry in a match, or null
create or replace function public.my_entry_in_match(m public.matches) returns uuid
language sql stable security definer set search_path = public as $$
  select e.id from entries e where e.id in (m.entry_a, m.entry_b) and (select public.my_competitor_id()) in (e.p1, e.p2) limit 1
$$;
revoke execute on function public.my_entry_in_match(public.matches) from public, anon, authenticated;

create or replace function public.report_score(p_match uuid, p_score jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare m matches; t tournaments; mine uuid; side text; who text; tz text; x record;
begin
  select * into m from matches where id = p_match for update;
  if m.id is null then raise exception 'Not your match.'; end if;
  mine := public.my_entry_in_match(m);
  if mine is null then raise exception 'Not your match.'; end if;
  if m.status in ('confirmed', 'walkover', 'void') then raise exception 'That score is confirmed. Ask the desk to change it.'; end if;
  select * into t from tournaments where id = m.tournament_id;
  select pl.timezone into tz from places pl where pl.id = t.place_id;
  if t.status <> 'generated' then raise exception 'That tournament is closed.'; end if;
  if (m.day + m.start_time) at time zone tz > now() then raise exception 'The match has not started yet.'; end if;
  side := public.check_score(t.sets_best_of, t.games_per_set, t.tiebreak, p_score);
  update matches set status = 'reported', score = p_score, winner = case when side = 'a' then m.entry_a else m.entry_b end,
         reported_by = (select public.my_competitor_id()), confirmed_by = null,
         note = case when m.score = p_score then m.note else null end where id = m.id;   -- the same score again keeps the dispute visible
  select split_part(name, ' ', 1) into who from competitors where id = (select public.my_competitor_id());
  for x in select unnest(array[e.p1, e.p2]) as cid from entries e where e.id = case when mine = m.entry_a then m.entry_b else m.entry_a end loop
    perform public.notify_competitor(x.cid, 'tourney_score', who || ' reported ' || public.score_text(p_score) || ' for your match at ' || t.name || '. Confirm it in the Tournaments tab.', 'match', m.id);
  end loop;
end $$;

create or replace function public.confirm_score(p_match uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare m matches; mine uuid; reporter_entry uuid; who text; tname text;
begin
  select * into m from matches where id = p_match for update;
  if m.id is null then raise exception 'Not your match.'; end if;
  mine := public.my_entry_in_match(m);
  if mine is null then raise exception 'Not your match.'; end if;
  if m.status <> 'reported' then raise exception 'Nothing to confirm yet.'; end if;
  select e.id into reporter_entry from entries e where e.id in (m.entry_a, m.entry_b) and m.reported_by in (e.p1, e.p2);
  if reporter_entry = mine then raise exception 'The other pair confirms.'; end if;
  if p_ok then
    update matches set status = 'confirmed', confirmed_by = (select public.my_competitor_id()), note = null where id = m.id;
  else
    update matches set note = coalesce(nullif(trim(p_note), ''), 'Disputed') where id = m.id;
    select split_part(name, ' ', 1) into who from competitors where id = (select public.my_competitor_id());
    select name into tname from tournaments where id = m.tournament_id;
    perform public.notify_competitor(m.reported_by, 'tourney_score', who || ' disputes the score of your match at ' || tname || '. The desk will settle it.', 'match', m.id);
  end if;
end $$;

-- The desk settles a match: a score, a walkover for one pair, or void (nobody's points move).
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
    w := p_winner; p_score := null; what := 'walkover';
  elsif p_status = 'void' then
    w := null; p_score := null; what := 'void';
  else
    raise exception 'Status must be confirmed, walkover or void.';
  end if;
  update matches set status = p_status, score = p_score, winner = w, reported_by = null, confirmed_by = null, note = null where id = m.id;
  for x in select unnest(array[e.p1, e.p2]) as cid from entries e where e.id in (m.entry_a, m.entry_b) loop
    perform public.notify_competitor(x.cid, 'tourney_score', 'The desk set your match at ' || t.name || ': ' || what || '.', 'match', m.id);
  end loop;
end $$;
revoke execute on function public.report_score(uuid, jsonb), public.confirm_score(uuid, boolean, text), public.set_score(uuid, text, jsonb, uuid) from public, anon;
grant execute on function public.report_score(uuid, jsonb), public.confirm_score(uuid, boolean, text), public.set_score(uuid, text, jsonb, uuid) to authenticated;

-- ---------------------------------------------------------------- B. closing moves the points; rankings
create table public.rating_events (
  id            uuid primary key default gen_random_uuid(),
  competitor_id uuid not null references public.competitors(id) on delete cascade,
  tournament_id uuid references public.tournaments(id) on delete set null,
  match_id      uuid references public.matches(id) on delete set null,
  before        numeric(7,2) not null,
  after         numeric(7,2) not null,
  delta         numeric(7,2) not null,
  seq           bigint generated always as identity,   -- order within one close (created_at is the same for all of them)
  created_at    timestamptz not null default now()
);
create index rating_events_competitor on public.rating_events (competitor_id, seq);
alter table public.rating_events enable row level security;
create policy rating_events_mine on public.rating_events for select to authenticated using (competitor_id = (select public.my_competitor_id()));
grant select on public.rating_events to authenticated;

-- Doubles Elo. A pair is the average of its players; every match of the tournament uses the ratings as they were when
-- the tournament closes (frozen in "pre"), so the order of matches does not matter. Walkover: result 1/0, margin 1.
-- Void: nobody moves. Returns the number of players whose rating moved.
create or replace function public.close_tournament(p_tournament uuid) returns int
language plpgsql security definer set search_path = public as $$
declare t tournaments; open_n int; m record; ra numeric; rb numeric; ea numeric; margin numeric; won int; lost int; x record; n int; d numeric;
begin
  select * into t from tournaments where id = p_tournament and place_id in (select public.my_place_ids()) for update;
  if t.id is null then raise exception 'Not your tournament.'; end if;
  if t.status = 'finished' then raise exception 'That tournament is already closed.'; end if;
  if t.status <> 'generated' then raise exception 'Set the matches first.'; end if;
  select count(*) into open_n from matches where tournament_id = t.id and status in ('scheduled', 'reported');
  if open_n > 0 then raise exception '% match(es) still need a score.', open_n; end if;
  drop table if exists pre;
  create temp table pre (competitor_id uuid primary key, rating numeric, played int, cur numeric, k numeric, cnt int default 0) on commit drop;
  insert into pre select c.id, c.rating, c.matches_played, c.rating, case when c.matches_played < 10 then 32 else 20 end, 0
    from competitors c where c.id in (select unnest(array[e.p1, e.p2]) from entries e join divisions dv on dv.id = e.division_id where dv.tournament_id = t.id and e.status = 'accepted') for update of c;
  for m in select mt.*, a.p1 as a1, a.p2 as a2, b.p1 as b1, b.p2 as b2 from matches mt join entries a on a.id = mt.entry_a join entries b on b.id = mt.entry_b
           where mt.tournament_id = t.id and mt.status in ('confirmed', 'walkover') order by mt.day, mt.start_time, mt.id loop
    select (pa1.rating + pa2.rating) / 2, (pb1.rating + pb2.rating) / 2 into ra, rb
      from pre pa1, pre pa2, pre pb1, pre pb2 where pa1.competitor_id = m.a1 and pa2.competitor_id = m.a2 and pb1.competitor_id = m.b1 and pb2.competitor_id = m.b2;
    ea := 1 / (1 + power(10::numeric, (rb - ra) / 400));
    if m.status = 'walkover' then margin := 1;
    else
      -- a super tie-break (third set to 10) counts as one game for the winner
      select coalesce(sum(case when o = 3 and greatest((s->>0)::int, (s->>1)::int) >= 10 then ((s->>0)::int > (s->>1)::int)::int else (s->>0)::int end), 0),
             coalesce(sum(case when o = 3 and greatest((s->>0)::int, (s->>1)::int) >= 10 then ((s->>1)::int > (s->>0)::int)::int else (s->>1)::int end), 0)
        into won, lost from jsonb_array_elements(m.score) with ordinality as x(s, o);
      margin := 1 + 0.5 * abs(won - lost) / greatest(won + lost, 1);
    end if;
    for x in select unnest(array[m.a1, m.a2]) cid, (case when m.winner = m.entry_a then 1 else 0 end) - ea as diff
             union all select unnest(array[m.b1, m.b2]), (case when m.winner = m.entry_b then 1 else 0 end) - (1 - ea) loop
      select round(p.k * margin * x.diff, 2) into d from pre p where p.competitor_id = x.cid;
      insert into rating_events (competitor_id, tournament_id, match_id, before, after, delta)
        select x.cid, t.id, m.id, p.cur, p.cur + d, d from pre p where p.competitor_id = x.cid;
      update pre set cur = cur + d, cnt = cnt + 1 where competitor_id = x.cid;
    end loop;
  end loop;
  update competitors c set rating = c.rating + (p.cur - p.rating), matches_played = c.matches_played + p.cnt from pre p where p.competitor_id = c.id and p.cnt > 0;
  update tournaments set status = 'finished' where id = t.id;
  select count(*) into n from pre where cnt > 0;
  perform public.notify_competitor(p.competitor_id, 'tourney_result',
      t.name || ' is closed. You ' || case when p.cur >= p.rating then 'gained ' else 'lost ' end || round(abs(p.cur - p.rating))::int || ' points, now ' || round(p.cur)::int || '.', 'tournament', t.id)
    from pre p where p.cnt > 0;
  return n;
end $$;

-- how everyone's points moved in a tournament I may see
create or replace function public.tournament_deltas(p_tournament uuid) returns table (competitor_id uuid, delta numeric, after numeric)
language sql stable security definer set search_path = public as $$
  select competitor_id, sum(delta), (array_agg(after order by seq desc))[1]
  from rating_events where tournament_id = p_tournament and p_tournament in (select public.visible_tournament_ids()) group by competitor_id
$$;

create or replace function public.country_ranking(p_country text, p_limit int default 100)
returns table (rank int, id uuid, tag text, name text, city text, rating int, matches_played int)
language sql stable security definer set search_path = public as $$
  select row_number() over (order by c.rating desc, c.matches_played desc, c.name)::int, c.id, c.tag, c.name, c.city, round(c.rating)::int, c.matches_played
  from competitors c where c.country = upper(p_country) order by 1 limit greatest(1, least(p_limit, 500))
$$;
create or replace function public.my_rank() returns int
language sql stable security definer set search_path = public as $$
  select r.rank from competitors me, lateral (
    select row_number() over (order by c.rating desc, c.matches_played desc, c.name)::int as rank, c.id from competitors c where c.country = me.country) r
  where me.user_id = auth.uid() and r.id = me.id
$$;
revoke execute on function public.close_tournament(uuid), public.tournament_deltas(uuid), public.country_ranking(text, int), public.my_rank() from public, anon;
grant execute on function public.close_tournament(uuid), public.tournament_deltas(uuid), public.country_ranking(text, int), public.my_rank() to authenticated;
alter publication supabase_realtime add table public.rating_events;
