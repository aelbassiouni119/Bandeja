-- 0021: the level test records not only how many of the 10 balls came back but how well, as one tap per block:
-- `fed_quality` / `pressure_quality` (skill name → 1 weak, 2 ok, 3 good) next to `fed` / `pressure`, on tests and drafts.
alter table public.assessments add column fed_quality jsonb not null default '{}', add column pressure_quality jsonb not null default '{}';
alter table public.test_drafts add column fed_quality jsonb not null default '{}', add column pressure_quality jsonb not null default '{}';

create or replace function public.rename_skill(p_coach uuid, p_old text, p_new text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_coach(p_coach) then raise exception 'Not allowed.'; end if;
  if length(trim(p_new)) = 0 then raise exception 'A skill needs a name.'; end if;
  update test_skills set name = p_new where coach_id = p_coach and name = p_old;
  update reviews set ratings = (ratings - p_old) || jsonb_build_object(p_new, ratings -> p_old)
    where coach_id = p_coach and ratings ? p_old;
  update assessments set
    scores        = (scores - p_old)   || jsonb_build_object(p_new, scores -> p_old),
    weights       = (weights - p_old)  || jsonb_build_object(p_new, weights -> p_old),
    fed           = case when fed ? p_old then (fed - p_old) || jsonb_build_object(p_new, fed -> p_old) else fed end,
    pressure      = case when pressure ? p_old then (pressure - p_old) || jsonb_build_object(p_new, pressure -> p_old) else pressure end,
    fed_quality      = case when fed_quality ? p_old then (fed_quality - p_old) || jsonb_build_object(p_new, fed_quality -> p_old) else fed_quality end,
    pressure_quality = case when pressure_quality ? p_old then (pressure_quality - p_old) || jsonb_build_object(p_new, pressure_quality -> p_old) else pressure_quality end
    where coach_id = p_coach and scores ? p_old;
end $$;
