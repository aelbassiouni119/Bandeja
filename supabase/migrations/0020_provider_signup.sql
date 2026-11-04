-- 0020: a club registers itself. The person who registers becomes the provider's main admin, adds the places
-- (with an address) and invites a desk login per place. Place desks run their place; the main admin sees all.

alter table public.places add column address text;

-- am I the main admin (not tied to a place) of any provider?
create or replace function public.is_main_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from venue_admins where user_id = auth.uid() and place_id is null)
$$;

-- A signed-in person with no role yet registers their club and becomes its main admin.
create or replace function public.register_provider(p_name text, p_country text, p_city text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare em text; pid uuid;
begin
  select lower(email) into em from auth.users where id = auth.uid();
  if em is null then raise exception 'Sign in first.'; end if;
  if exists (select 1 from coaches where user_id = auth.uid() or email = em) then raise exception 'That email belongs to a coach. One email is one role.'; end if;
  if exists (select 1 from players where user_id = auth.uid() or email = em) then raise exception 'That email belongs to a player. One email is one role.'; end if;
  if exists (select 1 from venue_admins where user_id = auth.uid() or email = em) then raise exception 'That email already runs a desk.'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'Enter the club''s name.'; end if;
  if upper(trim(coalesce(p_country, ''))) !~ '^[A-Z]{2}$' then raise exception 'Pick a country.'; end if;
  insert into providers (name, country, city) values (trim(p_name), upper(trim(p_country)), nullif(trim(coalesce(p_city, '')), '')) returning id into pid;
  insert into venue_admins (email, user_id, provider_id, place_id) values (em, auth.uid(), pid, null);
  return pid;
end $$;

create or replace function public.set_place_address(p_place uuid, p_address text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_place not in (select public.my_place_ids()) then raise exception 'Not your place.'; end if;
  update places set address = nullif(trim(coalesce(p_address, '')), '') where id = p_place;
end $$;

-- The main admin invites the desk of a place by email. The person signs up with that email and lands on their place.
create or replace function public.invite_place_desk(p_place uuid, p_email text) returns void
language plpgsql security definer set search_path = public as $$
declare em text; pid uuid; cur venue_admins;
begin
  em := lower(trim(coalesce(p_email, '')));
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter an email.'; end if;
  select provider_id into pid from places where id = p_place;
  if pid is null or not public.is_provider_admin(pid) then raise exception 'Only the main admin invites desks.'; end if;
  if exists (select 1 from coaches where email = em) then raise exception 'That email belongs to a coach. One email is one role.'; end if;
  if exists (select 1 from players where email = em) then raise exception 'That email belongs to a player. One email is one role.'; end if;
  select * into cur from venue_admins where email = em;
  if cur.id is not null and cur.provider_id <> pid then raise exception 'That email already runs a desk elsewhere.'; end if;
  if cur.id is not null and cur.place_id is null then raise exception 'That email is a main admin here.'; end if;
  insert into venue_admins (email, provider_id, place_id) values (em, pid, p_place)
    on conflict (email) do update set place_id = excluded.place_id;
end $$;

-- The main admin removes a place desk (never themselves, never another main admin).
create or replace function public.remove_place_desk(p_admin uuid) returns void
language plpgsql security definer set search_path = public as $$
declare cur venue_admins;
begin
  select * into cur from venue_admins where id = p_admin;
  if cur.id is null or not public.is_provider_admin(cur.provider_id) then raise exception 'Only the main admin removes desks.'; end if;
  if cur.place_id is null then raise exception 'Main admins are not removed here.'; end if;
  delete from venue_admins where id = p_admin;
end $$;

revoke execute on function public.is_main_admin(), public.register_provider(text, text, text), public.set_place_address(uuid, text), public.invite_place_desk(uuid, text), public.remove_place_desk(uuid) from public, anon;
grant execute on function public.is_main_admin(), public.register_provider(text, text, text), public.set_place_address(uuid, text), public.invite_place_desk(uuid, text), public.remove_place_desk(uuid) to authenticated;
