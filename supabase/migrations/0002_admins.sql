-- Bandeja: coach admins
-- An admin is a second login that may act as a coach (same rights as the coach row's owner).
-- Meant for the person maintaining the app, so they can test the coach side without the coach's
-- password. If the same login also has a player row under that coach, the app offers a
-- Coach / Player switch.

create table public.coach_admins (
  coach_id    uuid not null references public.coaches(id) on delete cascade,
  user_id     uuid references auth.users(id) on delete set null,
  email       text not null check (email = lower(email)),
  created_at  timestamptz not null default now(),
  primary key (coach_id, email),
  unique (coach_id, user_id)
);
create index on public.coach_admins (user_id);
alter table public.coach_admins enable row level security;
grant select, insert, update, delete on public.coach_admins to authenticated;

-- ---------------------------------------------------------------- helpers now include admins
create or replace function public.my_coach_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select id from coaches where user_id = auth.uid()
  union
  select coach_id from coach_admins where user_id = auth.uid()
$$;
create or replace function public.is_coach(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select c in (select public.my_coach_ids())
$$;
create or replace function public.can_write_avatar(path text) returns boolean
language sql stable security definer set search_path = public as $$
  select (storage.foldername(path))[1] in (select id::text from public.my_coach_ids() id)
      or exists (select 1 from players p where p.user_id = auth.uid()
                 and (storage.foldername(path))[1] = p.coach_id::text and (storage.foldername(path))[2] = p.id::text)
$$;

-- coaches row: owner or admin may read and update it
drop policy coach_self_read on public.coaches;
drop policy coach_self_update on public.coaches;
create policy coach_self_read on public.coaches for select to authenticated
  using (public.is_coach(id));
create policy coach_self_update on public.coaches for update to authenticated
  using (public.is_coach(id)) with check (public.is_coach(id));

-- admins: the coach (or another admin) manages the list; an admin sees their own row
create policy admins_coach on public.coach_admins for all to authenticated
  using (public.is_coach(coach_id)) with check (public.is_coach(coach_id));
create policy admins_self_read on public.coach_admins for select to authenticated
  using (user_id = auth.uid());

-- ---------------------------------------------------------------- account linking
create or replace function public.link_auth_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.email_confirmed_at is null then return new; end if;
  update public.coaches      set user_id = new.id where user_id is null and email = lower(new.email);
  update public.players      set user_id = new.id where user_id is null and email = lower(new.email);
  update public.coach_admins set user_id = new.id where user_id is null and email = lower(new.email);
  return new;
end $$;

create or replace function public.link_admin_on_insert() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.email := lower(trim(new.email));
  if new.user_id is null then
    select id into new.user_id from auth.users where lower(email) = new.email and email_confirmed_at is not null;
  end if;
  return new;
end $$;
create trigger link_admin_on_insert before insert or update of email on public.coach_admins
  for each row execute function public.link_admin_on_insert();

-- Run in the SQL editor:  select public.add_coach_admin('coach@email.com', 'admin@email.com');
create or replace function public.add_coach_admin(p_coach_email text, p_admin_email text) returns void
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  select id into cid from coaches where email = lower(p_coach_email);
  if cid is null then raise exception 'No coach with email %', p_coach_email; end if;
  insert into coach_admins (coach_id, email) values (cid, lower(trim(p_admin_email)))
    on conflict (coach_id, email) do nothing;
end $$;

-- ---------------------------------------------------------------- grants
revoke all on public.coach_admins from anon;
revoke execute on function public.add_coach_admin(text, text) from public, anon, authenticated;
-- my_coach_ids / is_coach / can_write_avatar keep their existing grants (create or replace preserves them).
