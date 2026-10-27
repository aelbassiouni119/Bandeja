-- 0006: live updates. Publish the tables the app watches so open apps reload when someone else changes them.
-- Realtime applies row level security to postgres_changes, so a client only hears about inserts and updates of rows it
-- may read. Deletes carry only the row id and are not filtered; the app just reloads, so nothing else is exposed.
do $$
declare t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  foreach t in array array['slots','slot_party','booking_requests','request_party','notifications','work_days','releases',
                           'players','groups','group_members','reviews','assessments','asks','coaches'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
