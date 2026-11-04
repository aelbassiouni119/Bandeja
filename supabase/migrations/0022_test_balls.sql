-- 0022: how many balls a coach feeds per block in the level test (was always 10). Counts are "came back out of N".
alter table public.coaches add column test_balls int not null default 10 check (test_balls between 3 and 50);
