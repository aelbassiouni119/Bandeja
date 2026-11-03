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
