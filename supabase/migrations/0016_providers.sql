-- 0016: providers and places. A provider (e.g. "JPadel") owns places; each place has courts and opening hours.
-- The desk belongs to a provider (optionally to one place of it) and adds coaches; coaches may work for several
-- providers and pick the place per session; players belong to their coach. Coach referrals are removed.
-- The admin table keeps its old name venue_admins (the auth-linking triggers depend on it).

-- ---------------------------------------------------------------- A. tables
create table public.providers (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (length(trim(name)) >= 2),
  created_at timestamptz not null default now()
);
create table public.places (
  id          uuid primary key default gen_random_uuid(),
  provider_id uuid not null references public.providers(id) on delete cascade,
  name        text not null check (length(trim(name)) >= 2),
  timezone    text not null default 'Europe/Zurich',
  open_time   time not null default '06:00',
  close_time  time not null default '23:00',
  position    int  not null default 0,
  created_at  timestamptz not null default now(),
  check (open_time < close_time)
);
create table public.provider_coaches (
  provider_id uuid not null references public.providers(id) on delete cascade,
  coach_id    uuid not null references public.coaches(id) on delete cascade,
  status      text not null default 'active' check (status in ('invited','active')),
  added_by    uuid references public.venue_admins(id) on delete set null,
  created_at  timestamptz not null default now(),
  primary key (provider_id, coach_id)
);
alter table public.providers enable row level security;
alter table public.places enable row level security;
alter table public.provider_coaches enable row level security;

-- everything that exists today goes under one provider with one place
insert into public.providers (name) values ('Bandeja');
insert into public.places (provider_id, name) select id, 'Bandeja' from public.providers;
alter table public.courts add column place_id uuid references public.places(id) on delete cascade;
alter table public.courts add column position int not null default 0;
update public.courts set place_id = (select id from public.places limit 1);
alter table public.courts alter column place_id set not null;
alter table public.venue_admins add column provider_id uuid references public.providers(id) on delete cascade;
alter table public.venue_admins add column place_id uuid references public.places(id) on delete set null;   -- null = whole provider
update public.venue_admins set provider_id = (select id from public.providers limit 1);
alter table public.venue_admins alter column provider_id set not null;
insert into public.provider_coaches (provider_id, coach_id) select (select id from public.providers limit 1), id from public.coaches;

-- ---------------------------------------------------------------- A. who is where
create or replace function public.my_provider_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select provider_id from venue_admins where user_id = auth.uid()
$$;
-- admin of the whole provider (not tied to one place)
create or replace function public.is_provider_admin(p uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from venue_admins where user_id = auth.uid() and provider_id = p and place_id is null)
$$;
create or replace function public.my_place_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select p.id from places p join venue_admins a on a.provider_id = p.provider_id
  where a.user_id = auth.uid() and (a.place_id is null or a.place_id = p.id)
$$;
-- providers my coach accounts work for
create or replace function public.my_coach_provider_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select provider_id from provider_coaches where status = 'active' and coach_id in (select public.my_coach_ids())
$$;
-- providers I may know about: as desk, as coach (invitations included, so the name can be shown), as player of a coach
create or replace function public.visible_provider_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select public.my_provider_ids()
  union select provider_id from provider_coaches where coach_id in (select public.my_coach_ids())
  union select provider_id from provider_coaches where status = 'active' and coach_id in (select public.my_coaches_as_player())
$$;
-- places I may see: the ones I administer, and every place of the providers I coach for or train at
create or replace function public.visible_place_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select public.my_place_ids()
  union select p.id from places p where p.provider_id in (
    select provider_id from provider_coaches where status = 'active'
      and (coach_id in (select public.my_coach_ids()) or coach_id in (select public.my_coaches_as_player())))
$$;
-- what the desk may read, by coach / court / slot
create or replace function public.desk_coach_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select coach_id from provider_coaches where provider_id in (select public.my_provider_ids())
$$;
create or replace function public.desk_court_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select id from courts where place_id in (select public.my_place_ids())
$$;
create or replace function public.desk_slot_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select id from slots where court_id in (select public.desk_court_ids())
$$;

create policy providers_read on public.providers for select to authenticated using (id in (select public.visible_provider_ids()));
create policy places_read on public.places for select to authenticated using (id in (select public.visible_place_ids()));
drop policy courts_read on public.courts;
create policy courts_read on public.courts for select to authenticated using (place_id in (select public.visible_place_ids()));
create policy provider_coaches_read on public.provider_coaches for select to authenticated
  using (coach_id in (select public.my_coach_ids()) or provider_id in (select public.my_provider_ids()));
grant select on public.providers, public.places, public.provider_coaches to authenticated;

-- the busy-times view only shows courts the caller may see
create or replace view public.court_busy_times with (security_invoker = false) as
  select s.court_id, s.day, s.start_time, s.duration, 'session'::text as kind
  from public.slots s where s.day >= current_date - 1 and s.court_id in (select id from public.courts where place_id in (select public.visible_place_ids()))
  union all
  select r.court_id, r.day, r.start_time, r.duration, 'rental'
  from public.rentals r where r.day >= current_date - 1 and r.court_id in (select id from public.courts where place_id in (select public.visible_place_ids()));

-- a coach created in the SQL editor joins the first provider; add_coach_to_provider (part C) links its own
create or replace function public.link_new_coach() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null and not exists (select 1 from provider_coaches where coach_id = new.id) then
    insert into provider_coaches (provider_id, coach_id) select id, new.id from providers order by created_at limit 1;
  end if;
  return null;
end $$;
create trigger link_new_coach after insert on public.coaches for each row execute function public.link_new_coach();

-- Run in the SQL editor:  select public.add_venue_admin('desk@email.com', 'JPadel');          -- whole provider (created if new)
--                         select public.add_venue_admin('x@email.com', 'JPadel', 'Oerlikon');  -- one place of it
drop function public.add_venue_admin(text);
create or replace function public.add_venue_admin(p_email text, p_provider text default null, p_place text default null) returns void
language plpgsql security definer set search_path = public as $$
declare pid uuid; plid uuid;
begin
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
  insert into venue_admins (email, provider_id, place_id) values (lower(trim(p_email)), pid, plid)
    on conflict (email) do update set provider_id = excluded.provider_id, place_id = excluded.place_id;
end $$;
revoke execute on function public.add_venue_admin(text, text, text) from public, anon, authenticated;

-- ---------------------------------------------------------------- A. grants
revoke execute on function public.my_provider_ids(), public.is_provider_admin(uuid), public.my_place_ids(), public.my_coach_provider_ids(),
  public.visible_provider_ids(), public.visible_place_ids(), public.desk_coach_ids(), public.desk_court_ids(), public.desk_slot_ids() from public, anon;
grant execute on function public.my_provider_ids(), public.is_provider_admin(uuid), public.my_place_ids(), public.my_coach_provider_ids(),
  public.visible_provider_ids(), public.visible_place_ids(), public.desk_coach_ids(), public.desk_court_ids(), public.desk_slot_ids() to authenticated;
revoke execute on function public.link_new_coach() from public, anon, authenticated;
