# Bandeja

Padel coaching app. The coach reviews sessions with taps, runs level tests, manages groups and a week-by-week calendar; players see their reviews, level and progress, request times (players get first pick before the WhatsApp group, the coach confirms every booking), open or join group sessions, and invite other players.

Installable web app (add to home screen on iPhone and Android). React + Vite on the front, Supabase (Postgres, Auth, Storage) behind it.

> **Future: several trainers.** Every table carries a `coach_id`, so more trainers, each with their own players, can be added later without a rebuild. Today one coach is set up by email (see step 3). What's missing for multi-trainer: a way for a player who trains with two coaches to switch between them in the app, and a sign-up flow for new trainers.

## Set up (once)

### 1. Supabase database
1. Supabase → **SQL Editor** → New query.
2. Paste all of `supabase/migrations/0001_init.sql` and run it.

### 2. Supabase emails (important)
Supabase's built-in email only delivers to members of your Supabase team and allows about 2 emails an hour, so players would never get their confirmation email. Before inviting players, set up your own SMTP in **Authentication → Emails → SMTP Settings**. Two quick free options:
- **Gmail:** host `smtp.gmail.com`, port `587`, user = your Gmail address, password = a Google *app password* (Google Account → Security → 2-Step Verification → App passwords).
- **Brevo:** free plan, verify a sender address, then use the SMTP host, login and key from Brevo's SMTP & API page.

Also set **Authentication → URL Configuration → Site URL** to your Vercel URL (step 4), and add the same URL under **Redirect URLs**. Confirmation and password-reset links point there.

Keep **Confirm email** switched on (Authentication → Providers → Email). Accounts are linked to players by email, and confirmation is what proves the person owns that email.

### 3. Make the coach account
In the SQL Editor:
```sql
select public.create_coach('hassouniko259@yahoo.com', 'Hassan Hamdy');
```
This creates the coach with Hassan's level test and a short starter list of review options (all editable in Settings). Then the coach opens the app, taps **Create an account** with that email, confirms it, and signs in.

The desk (front desk staff) is a third side of the app, one per padel **provider** (e.g. "JPadel"). A provider owns **places**, each with its own courts, opening hours and calendar. Create a desk login with `select public.add_venue_admin('their@email.com', 'JPadel');` in the SQL editor (the provider and its first place are created if new); add `, 'Oerlikon'` as a third argument for an admin who only sees one place. They then sign up with that email. A login that is also a coach or player gets a Coach / Player / Desk switch at the top. The desk sees every court of a place for a day, rents courts to walk-in customers, asks coaches to move sessions, adds coaches to the provider (a coach already on Bandeja gets an invitation to accept; a coach may work for several providers and picks the place when adding each session), and shapes its places on the Places page (name, opening hours, courts). Tournaments is a placeholder.

Only the first coach is made this way. Further coaches are invited by an existing coach from **Settings → Coaches** (name + email, then a message to send them). Each coach gets a separate calendar, players and groups. One email is either a coach or a player, and a player belongs to one coach.

### 4. Deploy on Vercel
1. vercel.com → **Add New → Project** → import this GitHub repo. Framework preset: **Vite** (detected).
2. Environment variables:
   - `VITE_SUPABASE_URL` = `https://xihmbuhkqcdqafdqarxe.supabase.co`
   - `VITE_SUPABASE_ANON_KEY` = the anon key from Supabase → Project Settings → API
3. Deploy. Every push to `main` redeploys.

### 5. (Optional) an admin login for testing
A second login that can act as the coach, without the coach's password. In the SQL Editor:
```sql
select public.add_coach_admin('hassouniko259@yahoo.com', 'you@example.com');
```
If the coach also adds that same email as a player, the app shows a **Coach / Player** switch in the top bar so you can test both sides from one account.

## Adding players
Coach → Players → **Add player** (name + email). The app gives you an invite message to send by WhatsApp. The player opens the link, taps **Create an account** with that exact email, confirms it, and lands in their account. If they signed up before you added them, they're linked as soon as you add them.

## Install on a phone
- **iPhone (Safari):** Share → **Add to Home Screen**.
- **Android (Chrome):** menu → **Install app**.

## Develop locally
```bash
cp .env.example .env   # fill in the two values
npm install
npm run dev
```

## How it's built
- `supabase/migrations/0011_availability.sql` — `court_busy_times` view: taken times per court, no names, for the Courts timetable coaches and players open before booking.
- `supabase/migrations/0012_overlaps.sql` — a coach can never have two overlapping sessions (whatever the court), every session has a court (a free one is picked when none is given; old court-less sessions are placed), deleting a slot tells the players ("no longer offered" / "was cancelled") and keeps their requests as declined, and the desk can't propose a move onto a time the coach already has.
- `supabase/migrations/0013_signup_link.sql` — fixes sign-up for players added by their coach (0005 had blocked the account-linking trigger).
- `supabase/migrations/0017_tournaments.sql` — tournaments, part 1: `competitors` (one profile per person with a short ID like `AMI-204` and a rating in points, seeded from the level test as `1000 + (level − 3) × 150`, else 1000), `providers.country/city`, `tournaments` / `divisions` / `entries` / `matches` / `tournament_blocks`; desk-only `create_tournament`, `update_tournament`, `publish_tournament`, `close_registration`, `delete_tournament`, `generate_matches` (round robin per division, scheduled on the chosen courts and days, blocked in `court_busy`); players `ensure_competitor`, `find_competitor`, `register_pair` (partner by ID, 48-hour hold, floor per player and ceiling on the pair's average), `answer_entry`, `withdraw_entry`. Scores, closing and rankings come in part 2.
- `supabase/migrations/0023_qa_fixes.sql` — after the QA pass: desks read only players and requests of their own provider; `booking_requests.place_id` and `request_session(..., p_court, p_place)` checked against the place's hours; `accept_requests` keeps the session at the player's provider and uses the requested place; a deleted booked session cancels its request and a removed coach declines their open requests there; walkover notices name the winners; `rename_skill` follows paused tests; `assessments.balls` / `test_drafts.balls` remember how many balls were fed; player cards stop at the player's provider.
- `supabase/migrations/0021_test_quality.sql` / `0022_test_balls.sql` — level test: one quality tap per block (weak, ok, good) and the coach's balls per block.
- `supabase/migrations/0020_provider_signup.sql` — a club registers itself: `register_provider(name, country, city)` makes the signed-in person (no other role) the main admin; `places.address` with `set_place_address`; the main admin `invite_place_desk(place, email)` / `remove_place_desk(admin)`; `is_main_admin()`. Place desks see only their place; the main admin picks a place or all of them at the top of the desk.
- `supabase/migrations/0019_player_provider.sql` — a player belongs to one provider (`players.provider_id`, picked by the coach when adding the player, changeable on the player's page) and sees only that provider's places, courts and offered times; a request for a new time may name a court (`booking_requests.court_id`, `request_session(..., p_court)`), which the coach's accept uses unless the coach picks another court or place; a court taken in the meantime refuses the accept with the court's name.
- `supabase/migrations/0018_scores.sql` — tournaments, part 2: players `report_score` (checked against the format: sets, games, tie-break, super tie-break in a deciding set) and the other pair `confirm_score` or disputes it; the desk `set_score` (score, walkover for one pair, or void); `close_tournament` freezes every player's current rating, applies the Elo change of each confirmed or walkover match, writes `rating_events` (before/after/delta per player per match, readable only by their owner) and updates `competitors`; `tournament_deltas` for the results table, `country_ranking` and `my_rank`.
- `supabase/migrations/0016_providers.sql` — providers and places: `providers`, `places` (opening hours), `provider_coaches`; courts belong to a place, desk admins to a provider (optionally one place: `add_venue_admin(email, provider, place)`); desk-only `add_coach_to_provider`, `remove_coach_from_provider` (cancels their upcoming sessions on the provider's courts and tells the players), `add_place`, `rename_place`, `set_place_hours`, `add_court`, `rename_court`, `remove_court`; coaches `accept_provider` / `decline_provider`; new sessions and rentals must fit the place's hours; `accept_requests(p_ids, p_court, p_place)`; coach referrals removed. Everything existing moves into one provider and place named "Bandeja" (rename them on the desk Places page).
- `supabase/migrations/0015_test_drafts.sql` — `test_drafts`: an unfinished level test is kept per player (coach only) and shows as "Level test for … not finished" with Continue / Discard on the Players screen.
- `supabase/migrations/0014_ticks.sql` — `coach_ticks`: one row per coach that the coach's players may read, bumped by triggers on every calendar change, so players get live updates for changes made by other players (realtime only delivers rows the subscriber can read).
- `supabase/migrations/0010_moves.sql` — `moves`: the desk proposes a new day/time/court for a session, the coach accepts or declines (`propose_move`, `answer_move`, `cancel_move`); players get a `moved` notice.
- `supabase/migrations/0009_courts.sql` — five courts, `slots.court_id`, `rentals` (walk-in customers, desk only), one clash rule per court (`court_busy`), `accept_requests(p_ids, p_court)`.
- `supabase/migrations/0008_desk.sql` — the desk role: `venue_admins`, `is_venue_admin()`, read policies for coaches/players/sessions (never reviews or notes), desk may invite coaches. Add one with `select public.add_venue_admin('desk@email.com');` in the SQL editor.
- `supabase/migrations/0007_shared_courts.sql` — superseded by 0009 (its per-coach rule is dropped there).
- `supabase/migrations/0006_realtime.sql` — adds the app's tables to the Realtime publication so open apps reload within a second of a change.
- `supabase/migrations/0005_own_name_photos.sql` — players choose their own name (`own_name`, what other players see) and photo; the coach's label stays `name`.
- `supabase/migrations/0004_coach_referrals.sql` — `invite_coach`, the one-role-per-email rule on `players`, and the `invited_coaches` view.
- `supabase/migrations/0003_requests.sql` — request-based booking (players request, the coach confirms one request per slot and the others are told), open group sessions that players can join or the coach can fill, and the `notifications` table written only by those functions.
- `supabase/migrations/0002_admins.sql` — `coach_admins`: extra logins that act as a coach (see step 5).
- `supabase/migrations/0001_init.sql` — tables, row level security, booking functions (`book_slot`, `request_session`, `respond_invite`, `accept_requests`, `release_slots`), account linking, photo storage rules.
  - Booking limits, party size (3 players, the coach is the 4th), and the off-day rule are enforced in the database, not just in the screens.
  - Coach-only notes live in `review_private`, which players can never read.
  - Players see other players only as name + photo through the `player_cards` view: everyone of the same coach who allows invites, plus people in a shared session.
- `supabase/tests/` — stubs and behaviour tests, run on plain Postgres (e.g. a `postgres:16` Docker container):
  `supabase/tests/fresh.sh <test>.sql` recreates a database in a `bandeja_pg` container (`docker run -d --name bandeja_pg -e POSTGRES_PASSWORD=pg postgres:16`), applies the stubs and every migration, and runs `rls_test.sql`, `admins_test.sql`, `requests_test.sql`, `coaches_test.sql`, `names_test.sql`, `courts_test.sql`, `desk_test.sql`, `moves_test.sql`, `overlap_test.sql`, `ticks_test.sql`, `drafts_test.sql`, `providers_test.sql` or `tournaments_test.sql`. The expected results are in the comments.
- `src/lib/store.tsx` — loads everything the signed-in person may see; `src/lib/derive.ts` combines it.
- `src/coach/*`, `src/player/*` — the two sides of the app. `src/styles.css` — design tokens, dark and light themes.

### Rules for changes (for Claude Code too)
- Every new table: `enable row level security`, write its policies, and add `grant select, insert, update, delete on public.<table> to authenticated;` (tables are not exposed automatically).
- Every new function the app calls: `grant execute on function ... to authenticated;` and never to `anon`.
- Anything players must not be able to bypass belongs in a database function, not only in the UI.

## Not in this first version
- Delivering notifications by email or push. They are stored in the `notifications` table and shown in the app (Home → Updates); sending them out still needs a mail service and a server function. The player settings already store the preferences.
- Players changing their own login email (ask the coach).
- Payments.

## Tournaments

A provider's desk creates a tournament at one of its places: days, hours, courts, match length and format, a registration deadline, and divisions as point bands (each player needs the floor, the pair's average must be under the ceiling). Once published, every player and coach in the provider's country sees it on their Tournaments tab, gets a player ID (e.g. `AMI-204`) and a rating, and registers as a pair by entering the partner's ID; the partner has 48 hours to accept or the entry is dropped. An invitation binds nobody until it is accepted: it never blocks the invited player, pending pairs take no spot, and spots go to the first pairs that accept. When registration closes, "Generate matches" builds a round robin per division, schedules it on the courts and blocks those times for sessions and rentals.

Ratings are doubles Elo: a pair's strength is the average of its players; `expected = 1 / (1 + 10^((opponents − us) / 400))`, `change = K × margin × (result − expected)` with K 32 for the first ten matches then 20 and margin 1.0–1.5 by games difference. Points move only through tournament results.

After a match either pair enters the score on the Tournaments tab; the other pair confirms it or disputes it, and a dispute goes to the desk, which can set any score, a walkover or a void. When every match has a score the desk closes the tournament: points are computed from the ratings as they stood at that moment (so match order does not matter), every player gets a result notice and a point on their rating curve, and the standings per division show each player's change. The Tournaments tab also shows the top 100 of the player's country and their own rank.

