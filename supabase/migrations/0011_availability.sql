-- 0011: court availability for coaches and players. Only times, never names: enough to see what is free.
create view public.court_busy_times with (security_invoker = false) as
  select s.court_id, s.day, s.start_time, s.duration, 'session'::text as kind
  from public.slots s where s.court_id is not null and s.day >= current_date - 1
  union all
  select r.court_id, r.day, r.start_time, r.duration, 'rental'
  from public.rentals r where r.day >= current_date - 1;
revoke all on public.court_busy_times from anon;
grant select on public.court_busy_times to authenticated;
