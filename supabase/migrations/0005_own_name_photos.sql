-- 0005: players choose their own name and photo.
-- players.name stays the coach's label (what the coach typed and sees). players.own_name is what the player
-- chose; other players, and the player themself, see own_name, falling back to the coach's label.
alter table public.players add column own_name text check (own_name is null or length(trim(own_name)) >= 2);

-- players may edit own_name, phone, photo, privacy and notification settings of their own row; the coach's label is the coach's
create or replace function public.guard_player_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.user_id is distinct from old.user_id and new.user_id is not null then
    raise exception 'Accounts are linked automatically by email.';
  end if;
  if public.is_coach(old.coach_id) then
    if new.own_name is distinct from old.own_name or new.photo_path is distinct from old.photo_path then
      raise exception 'Players choose their own name and photo.';
    end if;
    return new;
  end if;
  if (to_jsonb(new) - '{own_name,phone,photo_path,allow_invites,notif}'::text[])
     <> (to_jsonb(old) - '{own_name,phone,photo_path,allow_invites,notif}'::text[]) then
    raise exception 'Only your coach can change that';
  end if;
  return new;
end $$;

-- what players see of each other
create or replace view public.player_cards with (security_invoker = false, security_barrier = true) as
  select p.id, p.coach_id, coalesce(p.own_name, p.name) as name, p.photo_path, p.allow_invites
  from public.players p
  where public.can_see_player(p.id);

-- names inside notifications go to players, so use the chosen name
create or replace function public.first_name(pid uuid) returns text
language sql stable security definer set search_path = public as $$ select split_part(coalesce(own_name, name), ' ', 1) from players where id = pid $$;

-- photos: a coach writes only their own photo (<coach_id>/coach/...), a player only their own (<coach_id>/<player_id>/...)
create or replace function public.can_write_avatar(path text) returns boolean
language sql stable security definer set search_path = public as $$
  select ((storage.foldername(path))[1] in (select id::text from public.my_coach_ids() id) and (storage.foldername(path))[2] = 'coach')
      or exists (select 1 from players p where p.user_id = auth.uid()
                 and (storage.foldername(path))[1] = p.coach_id::text and (storage.foldername(path))[2] = p.id::text)
$$;
