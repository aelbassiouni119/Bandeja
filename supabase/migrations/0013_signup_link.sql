-- 0013: fix sign-up for players added by their coach. 0005 redefined guard_player_update without the
-- "no signed-in user" exit, so the account-linking trigger (run by Supabase Auth on email confirmation)
-- was refused with "Accounts are linked automatically by email." and sign-up failed with a database error.
create or replace function public.guard_player_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- No signed-in user (account-linking triggers, SQL editor): allowed.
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
  if (to_jsonb(new) - '{own_name,phone,photo_path,allow_invites,notif}'::text[])
     <> (to_jsonb(old) - '{own_name,phone,photo_path,allow_invites,notif}'::text[]) then
    raise exception 'Only your coach can change that';
  end if;
  return new;
end $$;
