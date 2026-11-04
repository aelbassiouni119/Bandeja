# Tournaments part 2 — scores, closing, rankings — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Players enter and confirm match scores, the desk overrides (score, walkover, void) and closes a tournament, which moves every player's points by doubles Elo; players see rankings and their own rating curve.

**Architecture:** One migration `0018_scores.sql` adds `rating_events`, score validation, the four score functions, `close_tournament`, `tournament_deltas`, `country_ranking` and `my_rank`. The client loader (`src/lib/tournaments.ts`) gains rating events, deltas and rankings; the shared Tournaments page gains a score sheet, a results table, rankings and the rating curve; the desk page gains per-match controls and Close tournament. Everything players can't be trusted with lives in SECURITY DEFINER functions with caller checks, as in 0017.

**Tech Stack:** Postgres (plpgsql), Supabase RLS, React 18 + TypeScript, Vite.

**Spec:** `docs/superpowers/specs/2026-11-03-tournaments-design.md` (sections "The rating", "What people see", "Data", "Tests"; build order item 2).

## Global Constraints

- New table → RLS + policies + `grant select ... to authenticated`; functions `grant execute ... to authenticated`; never anything to `anon`.
- Rating formula verbatim from the spec: `expected = 1/(1+10^((opp−us)/400))`, `margin = 1 + 0.5×|gamesWon−gamesLost|/gamesPlayed`, `change = K×margin×(result−expected)`, `K = 32 while matches_played < 10 else 20`; walkover result 1/0 margin 1.0; void no change; both players of a pair move by the same change; no caps.
- Ratings stored numeric(7,2), displayed rounded to integers.
- Desk functions: desk of the hosting place (`place_id in (select my_place_ids())`), as 0017 does.
- Tests run with `supabase/tests/fresh.sh tournaments_test.sql`; `\gset` lines carry no trailing comment; `reset request.jwt.claim.sub` after `reset role`; status strings instead of `raise exception` when earlier updates must survive.
- Copy: plain short sentences. Run `npm run build` before pushing.

## Review Focus

1. A score whose sets don't match the tournament format (best of 1 with two sets, 6–5, 8–6 without tie-break) must be refused with a message naming the problem, not stored. → Task 1 tests "7 bad scores".
2. A player reporting a score for a match they are not in, or confirming their own report, must be refused. → Task 1 tests "7 outsider" and "7 own confirm".
3. Closing with a match still waiting for a score must refuse and say how many. → Task 2 test "8 close refused".
4. Closing twice must not move points twice. → Task 2 test "8 re-close refused".
5. A rating shown on the Tournaments tab after close must equal the server's rounded value, and the player's curve must list the before/after of each match. → Task 2 test "8 events", Task 4 reads `rating_events` directly.

---

### Task 1: Score flow in SQL (report, confirm, dispute, desk override)

**Files:**
- Create: `supabase/migrations/0018_scores.sql` (part A)
- Test: `supabase/tests/tournaments_test.sql` (append section 7)

**Interfaces:**
- Consumes (0017): `matches`, `tournaments`, `entries`, `competitors`, `my_competitor_id()`, `my_place_ids()`, `notify_competitor(to, kind, text, ref_kind, ref)`, notification kinds `tourney_score`, `tourney_result`.
- Produces:
  - `public.check_score(p_best_of int, p_games int, p_tiebreak boolean, p_score jsonb) returns text` — 'a' or 'b' (the side with more sets), or raises with one of: `'A score needs sets like [[6,4],[6,3]].'`, `'Best of 1 has one set.'`, `'Best of 3 has two or three sets.'`, `'Set %: a set ends at % games with two clear, or % with the tie-break.'`, `'Nobody won two sets.'`. A deciding third set may also be a super tie-break: both numbers ≥ 0, winner ≥ 10 and two clear.
  - `public.report_score(p_match uuid, p_score jsonb) returns void` — caller is p1/p2 of entry_a or entry_b; match status `scheduled` or `reported`; the match's start (`day + start_time` in the place's `timezone`) is in the past, else `'The match has not started yet.'`; sets `status='reported', score, winner (entry id), reported_by=me, confirmed_by=null, note=null`; notifies both players of the other pair with kind `tourney_score`, text `'<First name> reported <6-4 6-3> for your match at <tournament>. Confirm it in the Tournaments tab.'`, ref_kind `match`.
  - `public.confirm_score(p_match uuid, p_ok boolean, p_note text default null) returns void` — caller is on the other pair than `reported_by`, status `reported`; ok → `status='confirmed', confirmed_by=me`; not ok → `note = coalesce(nullif(trim(p_note),''), 'Disputed')`, status stays `reported`, and the reporter is told `'<First name> disputes the score of your match at <tournament>. The desk will settle it.'` (kind `tourney_score`).
  - `public.set_score(p_match uuid, p_status text, p_score jsonb default null, p_winner uuid default null) returns void` — desk of the place; tournament status `generated`; `p_status in ('confirmed','walkover','void')`; confirmed needs a valid score (winner from it); walkover needs `p_winner` = entry_a or entry_b, score null; void clears score and winner; always clears `note`, sets `reported_by=null, confirmed_by=null`; notifies all four players `'The desk set your match at <tournament>: <6-4 6-3 | walkover | void>.'`.
  - Helper `public.score_text(p_score jsonb) returns text` → `'6-4 6-3'`.

- [ ] **Step 1: Append section 7 to the test** (after the last line of section 6):

```sql
-- ---------------------------------------------------------------- 7. scores: report, confirm, dispute, desk override
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.create_tournament(:'prov_a', :'place_a1', 'Points Cup', array[current_date+80], '09:00', '11:00', array[:'ca1'::uuid, :'ca2'::uuid], 60, 3, 6, true, now() + interval '7 days', '[{"name":"Open","min":0,"max":9999,"pairs":2}]') as t8 \gset
select public.publish_tournament(:'t8');
reset role;
select id as div8 from divisions where tournament_id = :'t8' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.register_pair(:'div8', :'tag_nora') as e23 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a3';
select public.answer_entry(:'e23', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.register_pair(:'div8', :'tag_omar') as e24 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a4';
select public.answer_entry(:'e24', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.close_registration(:'t8');
select public.generate_matches(:'t8');                                       -- 1
reset role;
select id as m8 from matches where tournament_id = :'t8' \gset
-- not played yet
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.report_score(:'m8', '[[6,4],[6,3]]');                          -- ERROR: The match has not started yet.
reset role;
update matches set day = current_date - 1 where id = :'m8';
update tournament_blocks set day = current_date - 1 where match_id = :'m8';
-- bad scores
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.report_score(:'m8', '"6-4"');                                  -- ERROR: A score needs sets like [[6,4],[6,3]].
select public.report_score(:'m8', '[[6,4]]');                                -- ERROR: Best of 3 has two or three sets.
select public.report_score(:'m8', '[[6,5],[6,3]]');                          -- ERROR: Set 1: a set ends at 6 games with two clear, or 7-6 with the tie-break.
select public.report_score(:'m8', '[[8,6],[6,3]]');                          -- ERROR: Set 1: ...
select public.report_score(:'m8', '[[6,4],[3,6]]');                          -- ERROR: Nobody won two sets.
reset role;
-- an outsider cannot report
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
select public.report_score(:'m8', '[[6,4],[6,3]]');                          -- ERROR: Not your match.
reset role;
-- lena reports a win 6-4 6-3 (her pair is entry_a or entry_b; the winner must be her entry)
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.report_score(:'m8', '[[6,4],[6,3]]');
select '7 reported' t, status, winner = :'e23' as lena_won, reported_by = :'lena' as by_lena from matches where id = :'m8';   -- reported | t | t
select public.confirm_score(:'m8', true);                                    -- ERROR: The other pair confirms.
reset role;
select '7 opponents told' t, count(*) from notifications where kind = 'tourney_score' and ref_id = :'m8';   -- 2
-- marco disputes, then omar confirms after lena re-reports the same
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.confirm_score(:'m8', false, 'It was 7-6 in the second');
reset role;
select '7 disputed' t, status, note from matches where id = :'m8';          -- reported | It was 7-6 in the second
select '7 reporter told' t, count(*) from notifications where kind = 'tourney_score' and player_id = (select id from players where email = 'lena@x.ch');   -- 1
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.report_score(:'m8', '[[6,4],[7,6]]');
reset role;
select '7 re-reported clears the note' t, note is null as ok, score::text from matches where id = :'m8';   -- t | [[6, 4], [7, 6]]
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a4';
select public.confirm_score(:'m8', true);
reset role;
select '7 confirmed' t, status, confirmed_by = :'omar' as by_omar from matches where id = :'m8';   -- confirmed | t
-- a player cannot report a confirmed match; the desk can still change it
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.report_score(:'m8', '[[6,4],[6,3]]');                          -- ERROR: That score is confirmed. Ask the desk to change it.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d2';
select public.set_score(:'m8', 'void');                                      -- ERROR: Not your tournament.
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.set_score(:'m8', 'walkover');                                  -- ERROR: A walkover needs the pair that gets the win.
select public.set_score(:'m8', 'confirmed', '[[6,4],[6,3]]');
select '7 desk set' t, status, score::text, winner = :'e23' as lena_won from matches where id = :'m8';   -- confirmed | [[6, 4], [6, 3]] | t
reset role;
select '7 all four told' t, count(*) from notifications where kind = 'tourney_score' and text like 'The desk set%';   -- 4
```

- [ ] **Step 2: Run the suite, see section 7 fail**

Run: `supabase/tests/fresh.sh tournaments_test.sql 2>&1 | grep -n "^ 7 \|function public.report_score\|does not exist" | head`
Expected: `function public.report_score(unknown, unknown) does not exist` lines; no "7 ..." result rows.

- [ ] **Step 3: Write `0018_scores.sql` part A**: header comment, `score_text`, `check_score`, `report_score`, `confirm_score`, `set_score`, grants (`revoke ... from public, anon; grant execute ... to authenticated`; `check_score`/`score_text` internal: revoke from authenticated too). Match ownership: `my_competitor_id()` equals p1/p2 of entry_a or entry_b. Place time zone: `select pl.timezone from places pl join tournaments t on t.place_id = pl.id`. Error texts exactly as in the Interfaces block; status messages: `'Not your match.'`, `'That score is confirmed. Ask the desk to change it.'`, `'The other pair confirms.'`, `'Nothing to confirm yet.'`, `'Not your tournament.'`, `'A walkover needs the pair that gets the win.'`, `'That tournament is closed.'`.

- [ ] **Step 4: Run the suite**

Run: `supabase/tests/fresh.sh tournaments_test.sql 2>&1 | grep -n "^ 7 \|ERROR" | tail -40`
Expected: every `7 ...` row matches its comment; the only ERRORs are the ones commented as expected (plus the known expected-negative lines from sections 1–6). Run also `for f in supabase/tests/*_test.sql; do supabase/tests/fresh.sh $(basename $f) > /dev/null 2>&1 || echo "FAIL $f"; done` → nothing printed... fresh.sh exits 0 regardless; instead grep each suite's output for unexpected `ERROR` as in part 1.

- [ ] **Step 5: Commit** `git add supabase && git commit -m "Scores: players report and confirm, dispute goes to the desk, desk sets score, walkover or void"`

### Task 2: Closing a tournament moves the points; rankings

**Files:**
- Modify: `supabase/migrations/0018_scores.sql` (part B)
- Test: `supabase/tests/tournaments_test.sql` (append section 8)

**Interfaces:**
- Produces:
  - table `public.rating_events(id uuid pk, competitor_id uuid → competitors on delete cascade, tournament_id uuid → tournaments on delete set null, match_id uuid → matches on delete set null, before numeric(7,2), after numeric(7,2), delta numeric(7,2), created_at timestamptz default now())`; RLS: select own rows (`competitor_id = (select my_competitor_id())`); grant select to authenticated; realtime not needed.
  - `public.close_tournament(p_tournament uuid) returns int` — desk of the place; status must be `generated` else `'Set the matches first.'` / `'That tournament is already closed.'`; if any match is `scheduled` or `reported` → `'% match(es) still need a score.'` (count); for each `confirmed`/`walkover` match in `(day, start_time)` order: pair ratings = average of the two players' **current** `competitors.rating` as read once at the start of the close (frozen in a temp table `pre(competitor_id, rating, played)`), so every match of the tournament uses the same pre-tournament values; per player `K = case when pre.played < 10 then 32 else 20 end`; margin from the games of `score` (walkover: 1.0); `change = K × margin × (result − expected)` where result 1 for the winner pair; insert one `rating_events` row per player per match with running `before`/`after`; at the end `update competitors set rating = rating + sum(delta), matches_played = matches_played + count` for every player who had a counted match; `status = 'finished'`; notify each such player `tourney_result`: `'<tournament> is closed. You <gained|lost> <n> points, now <rating>.'` (n and rating rounded); return the number of players updated.
  - `public.tournament_deltas(p_tournament uuid) returns table(competitor_id uuid, delta numeric, after numeric)` — for tournaments in `visible_tournament_ids()`; sums `rating_events` per competitor; used by both the desk results table and players.
  - `public.country_ranking(p_country text, p_limit int default 100) returns table(rank int, id uuid, tag text, name text, city text, rating int, matches_played int)` — from `competitor_cards` where country matches, `rating desc, matches_played desc, name`; `rank` via `row_number()`.
  - `public.my_rank() returns int` — my position in my own country's ranking, null without a profile.
- [ ] **Step 1: Append section 8 to the test**

```sql
-- ---------------------------------------------------------------- 8. closing moves the points
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.close_tournament(:'t1');                                       -- ERROR: 7 matches still need a score.
select public.close_tournament(:'t8') as closed \gset
select '8 players updated' t, :closed as n;                                  -- 4
select '8 finished' t, status from tournaments where id = :'t8';             -- finished
reset role;
-- Lena 1150 & Nora 1300 (avg 1225) beat Marco 850 & Omar 1000 (avg 925) 6-4 6-3:
-- expected 0.849020, margin 1 + 0.5*5/19 = 1.131579, change 32*1.131579*0.150980 = 5.47
select '8 ratings' t, name, rating, matches_played from competitors where id in (:'lena', :'nora', :'marco', :'omar') order by name;
--   Lena H 1155.47 1 | Marco B 844.53 1 | Nora F 1305.47 1 | Omar O 994.53 1
select '8 events' t, count(*), min(before), max(after) from rating_events where tournament_id = :'t8';   -- 4 | 850.00 | 1305.47
select '8 untouched players unchanged' t, rating from competitors where id = :'paul';   -- 1000.00
select '8 players told' t, count(*) from notifications where kind = 'tourney_result';  -- 4
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.close_tournament(:'t8');                                       -- ERROR: That tournament is already closed.
select public.set_score(:'m8', 'void');                                      -- ERROR: That tournament is closed.
reset role;
-- deltas are visible to players of the country; events only to their owner
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select '8 marco sees deltas' t, count(*), min(delta) from public.tournament_deltas(:'t8');   -- 4 | -5.47
select '8 marco sees only his events' t, count(*) from rating_events;                        -- 1
select '8 ranking' t, rank, name from public.country_ranking('CH', 3);        -- 1 Nora F, 2 C? Player..., (Nora first at 1305)
select '8 my rank' t, public.my_rank() > 1 as ok;                             -- t
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000b1';
select '8 paul DE ranking' t, count(*) from public.country_ranking('DE', 100);  -- 1
reset role;
-- walkover and void: a second tournament, Lena & Nora lose by walkover (K still 32, margin 1): change -32*0.849 = -27.17
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.create_tournament(:'prov_a', :'place_a1', 'Walkover Cup', array[current_date+90], '09:00', '11:00', array[:'ca1'::uuid, :'ca2'::uuid], 60, 1, 6, false, now() + interval '7 days', '[{"name":"Open","min":0,"max":9999,"pairs":3}]') as t9 \gset
select public.publish_tournament(:'t9');
reset role;
select id as div9 from divisions where tournament_id = :'t9' \gset
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select public.register_pair(:'div9', :'tag_nora') as e25 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a3';
select public.answer_entry(:'e25', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a2';
select public.register_pair(:'div9', :'tag_omar') as e26 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a4';
select public.answer_entry(:'e26', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
select public.register_pair(:'div9', :'tag_c2') as e27 \gset
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c2';
select public.answer_entry(:'e27', true);
reset role;
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000d1';
select public.close_registration(:'t9');
select public.generate_matches(:'t9');                                       -- 3
select public.set_score((select id from matches where tournament_id = :'t9' and :'e25' in (entry_a, entry_b) and :'e26' in (entry_a, entry_b)), 'walkover', null, :'e26');
select public.set_score((select id from matches where tournament_id = :'t9' and :'e25' in (entry_a, entry_b) and :'e27' in (entry_a, entry_b)), 'void');
select public.set_score((select id from matches where tournament_id = :'t9' and :'e26' in (entry_a, entry_b) and :'e27' in (entry_a, entry_b)), 'void');
select public.close_tournament(:'t9') as closed9 \gset
reset role;
select '8 walkover counted, void not' t, :closed9 as players_updated;         -- 4
select '8 lena after walkover loss' t, rating, matches_played from competitors where id = :'lena';   -- 1155.47 - 32*expected(1230.47 vs 919.53) ≈ 1128.1 | 2
select '8 c1 unchanged by void' t, matches_played from competitors c join auth.users u on u.id = c.user_id where u.email = 'c1@x.ch';   -- 0
```
(The implementer computes the exact `8 lena after walkover loss` value with the formula from the updated ratings: us = (1155.47+1305.47)/2, opp = (844.53+994.53)/2, K 32, margin 1, result 0; writes it in the comment and checks the output.)

- [ ] **Step 2: Run, see section 8 fail** — `grep "close_tournament" ` → `function public.close_tournament(unknown) does not exist`.
- [ ] **Step 3: Write part B** of `0018_scores.sql`: `rating_events`, `close_tournament`, `tournament_deltas`, `country_ranking`, `my_rank`, grants.
- [ ] **Step 4: Run the suite**; every `8 ...` row matches. Then the full battery of suites (as in Task 1 step 4).
- [ ] **Step 5: Commit** `git commit -m "Close tournament: doubles Elo from pre-tournament ratings, rating events, result notices; country rankings"`

### Task 3: Client loader and helpers

**Files:**
- Modify: `src/lib/types.ts` (add `RatingEvent`, `Delta`, `RankRow`), `src/lib/tournaments.ts`

**Interfaces:**
- Produces in `TData`: `events: RatingEvent[]` (mine, oldest first), `deltas: Record<tournamentId, Delta[]>` for finished tournaments I may see, `ranking: RankRow[]` (my country, 100), `myRank: number | null`.
- Types: `RatingEvent { id; competitor_id; tournament_id: string|null; match_id: string|null; before: number; after: number; delta: number; created_at }`, `Delta { competitor_id: string; delta: number; after: number }`, `RankRow { rank: number; id: string; tag: string; name: string; city: string|null; rating: number; matches_played: number }`.
- Helpers: `scoreText(score: number[][] | null): string` ('6-4 6-3' or ''), `matchStatusText(td, m, meEntryId?)` → 'scores open after the match' | 'waiting for the score' | 'reported by X, waiting for the other pair' | 'confirmed' | 'walkover' | 'void' | 'disputed'; `pairOfMe(td, m)` → my entry id in the match or undefined; `results(td, t)` → per division, rows `{ entry, wins, setsWon, gamesWon, deltaPerPlayer: Record<cid, number> }` sorted by wins desc, sets diff, games diff; `canReport(td, m)` → match in the past and status scheduled/reported and I'm in it; `canConfirm(td, m)` → status reported, I'm in it, my pair ≠ reporter's pair.
- `loadTournaments()` reads: `rating_events` (`select *` order created_at), `country_ranking` with `p_country = me.country` (skip without profile), `my_rank`, and `tournament_deltas` for each finished visible tournament (parallel). Cards must also cover `ranking` ids (already have name) — not needed. Numeric columns come as strings: `Number()` them.
- realtime: also subscribe to `competitors` is not readable broadly; `rating_events` own rows readable → subscribe to `rating_events`.

- [ ] **Step 1: Add types and helpers; extend `loadTournaments`**. `npm run build` → green.
- [ ] **Step 2: Commit** `git commit -m "Tournament loader: rating events, deltas, rankings, score helpers"`

### Task 4: Players and coaches: score sheet, results, rankings, rating curve

**Files:**
- Modify: `src/shared/Tournaments.tsx`, `src/ui/kit.tsx` (add `RatingChart`), `src/styles.css` (append `.score-row`, `.rank-row` if needed)

**Interfaces:**
- `RatingChart({ hist }: { hist: [string, number][] })` in kit: same look as `LevelChart` but integer ticks at a step of 25/50/100 chosen so there are 3–6 lines, labels plain numbers; with fewer than 2 points shows `'Your curve starts after your first tournament.'`.
- `MySchedule` rows: show `scoreText` and `matchStatusText`; a **Enter score** / **Change score** button when `canReport`; **Confirm** and **Dispute** when `canConfirm`. Confirm toasts `'Confirmed. Points move when the desk closes the tournament.'`.
- `ScoreSheet({ td, m, onClose, onDone })`: one row per set with two `Stepper`s (us / them, 0–7, third set 0–15 for a super tie-break), sets count from `sets_best_of` (best of 3 shows a third set only when the first two are split), submits `report_score` with the score oriented as `[a, b]` for `entry_a`/`entry_b` (swap if I'm entry_b); server validation errors shown as toasts.
- `DisputeSheet` minimal: a text input for the note, calls `confirm_score(p_ok false, p_note)`.
- Results panel inside `TournamentCard` when `t.status === 'finished'` and I was in it: table per division from `results(td, t)`: pair, W, sets, games, points change per player (`+5` / `−5`).
- `ProfileCard`: shows `#rank in <country>` when `myRank`, and the `RatingChart` built from `events` as `[created_at date, after]` with a first point `[first event date, first before]`.
- New `Rankings` panel under the schedule: top 100 of my country with rank, name, tag, rating, highlighting me; if I'm not in the list, a line `'You are #<myRank>'`.
- `upcoming` keeps open/closed/generated; finished tournaments I played appear under a **Finished** panel (last 5).

- [ ] **Step 1: Build the UI; `npm run build` green.**
- [ ] **Step 2: Playwright smoke** (optional, scratchpad `pw`): render the page with a fake `TData`? Skip if the harness isn't set up; the build is the gate.
- [ ] **Step 3: Commit** `git commit -m "Tournaments tab: enter and confirm scores, results, rankings, rating curve"`

### Task 5: Desk: match controls and Close tournament

**Files:**
- Modify: `src/desk/Tournaments.tsx`

**Interfaces:**
- Schedule rows get `scoreText`, status text (incl. `disputed` with the note) and a **Set** button opening `DeskScoreSheet({ td, t, m })` with three choices via `Pick`: Score (two steppers per set like the player sheet, orientation a/b as listed), Walkover (pick the winning pair), Void; calls `set_score`.
- `Close tournament` button when `t.status === 'generated'` and every match is `confirmed|walkover|void`; otherwise a muted line `'<n> matches still need a score.'`. Toast `'Closed. Points updated for {n} players.'` (reuse `call` which replaces `{n}` with a numeric result).
- Finished tournaments show the results table (same `results()` helper) with per-player deltas.
- The placeholder sentence `'Scores and closing come with the next update.'` goes away.

- [ ] **Step 1: Build; `npm run build` green.**
- [ ] **Step 2: Commit** `git commit -m "Desk: set scores, walkover and void, close the tournament and see the results"`

### Task 6: Docs, status, PR

- [ ] README: section "0018" under migrations and extend "Tournaments" (score flow, closing, rankings). `.claude/status.md` overwritten (≤15 lines).
- [ ] Push `tournaments-2`, open PR #4 with the summary, then the Opus review (as in part 1) and a fix pass.
