-- 0008: the desk (venue admin) role. People at the front desk: they see every coach, customer and session,
-- invite coaches, and (from 0009 on) rent courts and move sessions. They never see reviews or notes.
create table public.venue_admins (
  id         uuid primary key default gen_random_uuid(),
  email      text not null unique check (email = lower(email)),
  user_id    uuid unique references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
alter table public.venue_admins enable row level security;

create or replace function public.is_venue_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from venue_admins where user_id = auth.uid())
$$;

-- a desk login may read the admin list; nothing is written from the app
create policy venue_admins_read on public.venue_admins for select to authenticated using (public.is_venue_admin());
grant select on public.venue_admins to authenticated;

-- link by confirmed email, like coaches and coach_admins
create or replace function public.link_auth_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.email_confirmed_at is null then return new; end if;
  update public.coaches      set user_id = new.id where user_id is null and email = lower(new.email);
  update public.players      set user_id = new.id where user_id is null and email = lower(new.email);
  update public.coach_admins set user_id = new.id where user_id is null and email = lower(new.email);
  update public.venue_admins set user_id = new.id where user_id is null and email = lower(new.email);
  return new;
end $$;
create or replace function public.link_venue_admin_on_insert() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.email := lower(trim(new.email));
  if new.user_id is null then
    select id into new.user_id from auth.users where lower(email) = new.email and email_confirmed_at is not null;
  end if;
  return new;
end $$;
create trigger link_venue_admin_on_insert before insert or update of email on public.venue_admins
  for each row execute function public.link_venue_admin_on_insert();

-- Run in the SQL editor:  select public.add_venue_admin('desk@email.com');
create or replace function public.add_venue_admin(p_email text) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into venue_admins (email) values (lower(trim(p_email))) on conflict (email) do nothing;
end $$;
revoke execute on function public.add_venue_admin(text) from public, anon, authenticated;

-- ---------------------------------------------------------------- what the desk may read
create policy coaches_desk_read        on public.coaches          for select to authenticated using (public.is_venue_admin());
create policy players_desk_read        on public.players          for select to authenticated using (public.is_venue_admin());
create policy slots_desk_read          on public.slots            for select to authenticated using (public.is_venue_admin());
create policy slot_party_desk_read     on public.slot_party       for select to authenticated using (public.is_venue_admin());
create policy requests_desk_read       on public.booking_requests for select to authenticated using (public.is_venue_admin());
create policy request_party_desk_read  on public.request_party    for select to authenticated using (public.is_venue_admin());
create policy groups_desk_read         on public.groups           for select to authenticated using (public.is_venue_admin());
create policy group_members_desk_read  on public.group_members    for select to authenticated using (public.is_venue_admin());
create policy work_days_desk_read      on public.work_days        for select to authenticated using (public.is_venue_admin());

-- ---------------------------------------------------------------- the desk may invite coaches (no referrer)
create or replace function public.invite_coach(p_email text, p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare em text; referrer uuid; cid uuid; uid uuid;
begin
  select c.id into referrer from coaches c where c.id in (select public.my_coach_ids()) order by c.created_at, c.id limit 1;
  if referrer is null and not public.is_venue_admin() then raise exception 'Only a coach can invite coaches.'; end if;
  em := lower(trim(coalesce(p_email, '')));
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email.'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'Enter their name.'; end if;
  if exists (select 1 from coaches where email = em) then raise exception 'That email is already a coach.'; end if;
  if exists (select 1 from players where email = em) then
    raise exception 'That email belongs to a player. One email is either a coach or a player.';
  end if;
  if exists (select 1 from venue_admins where email = em) then raise exception 'That email belongs to the desk.'; end if;
  if exists (select 1 from coach_admins where email = em) then raise exception 'That email already helps run a coach account.'; end if;
  select id into uid from auth.users where lower(email) = em and email_confirmed_at is not null;
  insert into coaches (email, name, user_id, invited_by) values (em, trim(p_name), uid, referrer) returning id into cid;
  perform public.seed_coach_defaults(cid);
  return cid;
end $$;

revoke execute on function public.is_venue_admin() from public, anon;
grant execute on function public.is_venue_admin() to authenticated;
revoke execute on function public.link_venue_admin_on_insert() from public, anon, authenticated;
