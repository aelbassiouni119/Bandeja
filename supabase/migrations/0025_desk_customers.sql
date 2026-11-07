-- 0025: the desk adds customers by name and email and hands each one to a coach. Handing over creates the
-- coach's normal player row, so the coach sees the player at once and the account links on sign-up as usual.

create table public.provider_players (
  id          uuid primary key default gen_random_uuid(),
  provider_id uuid not null references public.providers(id) on delete cascade,
  name        text not null check (length(trim(name)) >= 2),
  email       text not null check (email = lower(email)),
  phone       text,
  coach_id    uuid references public.coaches(id) on delete set null,     -- the coach they were handed to
  player_id   uuid references public.players(id) on delete set null,     -- the player row that created
  added_by    uuid references public.venue_admins(id) on delete set null,
  created_at  timestamptz not null default now(),
  unique (provider_id, email)
);
alter table public.provider_players enable row level security;
create policy provider_players_desk on public.provider_players for select to authenticated
  using (provider_id in (select public.my_provider_ids()));
grant select on public.provider_players to authenticated;

alter table public.players add column added_by_desk boolean not null default false;

create or replace function public.add_customer(p_name text, p_email text, p_phone text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare pid uuid; em text; me venue_admins; rid uuid;
begin
  select * into me from venue_admins where user_id = auth.uid() limit 1;
  if me.id is null then raise exception 'Only the desk adds customers.'; end if;
  pid := me.provider_id;
  em := lower(trim(p_email));
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email address.'; end if;
  if exists (select 1 from coaches where email = em) then raise exception 'That email belongs to a coach.'; end if;
  if exists (select 1 from venue_admins where email = em) then raise exception 'That email belongs to the desk. Use a personal email for a player.'; end if;
  if exists (select 1 from provider_players where provider_id = pid and email = em) then raise exception 'That customer is already on the list.'; end if;
  insert into provider_players (provider_id, name, email, phone, added_by)
    values (pid, trim(p_name), em, nullif(trim(coalesce(p_phone, '')), ''), me.id) returning id into rid;
  return rid;
end $$;

create or replace function public.assign_customer_coach(p_customer uuid, p_coach uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare cu provider_players; plid uuid; today date;
begin
  select * into cu from provider_players where id = p_customer;
  if cu.id is null or cu.provider_id not in (select public.my_provider_ids()) then raise exception 'Not your customer.'; end if;
  if cu.coach_id is not null then raise exception 'That customer already has a coach.'; end if;
  if not exists (select 1 from provider_coaches pc where pc.coach_id = p_coach and pc.provider_id = cu.provider_id and pc.status = 'active') then
    raise exception 'That coach is not active at your club.';
  end if;
  select id into plid from players where coach_id = p_coach and email = cu.email;
  if plid is null then
    today := public.coach_now(p_coach)::date;
    insert into players (coach_id, provider_id, name, email, phone, since, added_by_desk)
      values (p_coach, cu.provider_id, cu.name, cu.email, cu.phone, today, true) returning id into plid;
    insert into level_history (coach_id, player_id, day, level) values (p_coach, plid, today, 2);
  end if;
  update provider_players set coach_id = p_coach, player_id = plid where id = cu.id;
  return plid;
end $$;

revoke execute on function public.add_customer(text, text, text), public.assign_customer_coach(uuid, uuid) from public, anon;
grant execute on function public.add_customer(text, text, text), public.assign_customer_coach(uuid, uuid) to authenticated;
