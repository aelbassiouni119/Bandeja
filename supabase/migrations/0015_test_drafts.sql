-- 0015: an unfinished level test is kept, not lost. One draft per player; the coach continues or discards it from the
-- Players screen. Players never see drafts (the result only exists once the coach saves the test as an assessment).
create table public.test_drafts (
  coach_id   uuid not null references public.coaches(id) on delete cascade,
  player_id  uuid not null references public.players(id) on delete cascade,
  scores     jsonb not null default '{}',
  fed        jsonb not null default '{}',
  pressure   jsonb not null default '{}',
  updated_at timestamptz not null default now(),
  primary key (player_id),
  foreign key (player_id, coach_id) references public.players(id, coach_id) on delete cascade
);
alter table public.test_drafts enable row level security;
create policy test_drafts_coach on public.test_drafts for all to authenticated
  using (public.is_coach(coach_id)) with check (public.is_coach(coach_id));
grant select, insert, update, delete on public.test_drafts to authenticated;

create or replace function public.touch_test_draft() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;
create trigger touch_test_draft before update on public.test_drafts for each row execute function public.touch_test_draft();
revoke execute on function public.touch_test_draft() from public, anon, authenticated;

do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'test_drafts') then
    execute 'alter publication supabase_realtime add table public.test_drafts';
  end if;
end $$;
