-- 0004: coach referrals. A coach invites another coach by email; one email is either a coach or a player,
-- and a player belongs to exactly one coach. Each coach keeps a separate workspace (everything is per coach_id).
alter table public.coaches add column invited_by uuid references public.coaches(id) on delete set null;

-- ---------------------------------------------------------------- one role per email
create or replace function public.guard_player_email() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.email := lower(trim(new.email));
  if exists (select 1 from coaches where email = new.email) then
    raise exception 'That email belongs to a coach.';
  end if;
  if exists (select 1 from players where email = new.email and coach_id <> new.coach_id and id <> new.id) then
    raise exception 'That player already has a coach.';
  end if;
  return new;
end $$;
create trigger guard_player_email before insert or update of email on public.players
  for each row execute function public.guard_player_email();

-- ---------------------------------------------------------------- invite a coach
create or replace function public.invite_coach(p_email text, p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare em text; referrer uuid; cid uuid; uid uuid;
begin
  select id into referrer from public.my_coach_ids() id limit 1;
  if referrer is null then raise exception 'Only a coach can invite coaches.'; end if;
  em := lower(trim(coalesce(p_email, '')));
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email.'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'Enter their name.'; end if;
  if exists (select 1 from coaches where email = em) then raise exception 'That email is already a coach.'; end if;
  if exists (select 1 from players where email = em) then
    raise exception 'That email belongs to a player. One email is either a coach or a player.';
  end if;
  select id into uid from auth.users where lower(email) = em and email_confirmed_at is not null;
  insert into coaches (email, name, user_id, invited_by) values (em, trim(p_name), uid, referrer) returning id into cid;
  perform public.seed_coach_defaults(cid);
  return cid;
end $$;

-- Coaches I invited: name and sign-up state only. The view runs as its owner on purpose: coaches RLS only shows
-- a coach their own row, so the where clause on my_coach_ids() is the access control here.
create view public.invited_coaches with (security_invoker = false) as
  select id, name, email, user_id, invited_by, created_at from public.coaches
  where invited_by in (select public.my_coach_ids());

-- ---------------------------------------------------------------- grants
revoke all on public.invited_coaches from anon;
grant select on public.invited_coaches to authenticated;
revoke execute on function public.invite_coach(text, text) from public, anon;
grant execute on function public.invite_coach(text, text) to authenticated;
revoke execute on function public.guard_player_email() from public, anon, authenticated;
