# Bandeja

Padel coaching app. The coach reviews sessions with taps, runs level tests, manages groups and a week-by-week calendar; players see their reviews, level and progress, request times (players get first pick before the WhatsApp group, the coach confirms every booking), open or join group sessions, and invite other players.

Installable web app (add to home screen on iPhone and Android). React + Vite on the front, Supabase (Postgres, Auth, Storage) behind it.

> **Future: several trainers.** Every table carries a `coach_id`, so more trainers, each with their own players, can be added later without a rebuild. Today one coach is set up by email (see step 3). What's missing for multi-trainer: a way for a player who trains with two coaches to switch between them in the app, and a sign-up flow for new trainers.

## Set up (once)

### 1. Supabase database
1. In Supabase, open **SQL Editor** and start a new query.
2. Paste all of `supabase/migrations/0001_init.sql` and run it.

### 2. Supabase emails (important)
Supabase's built-in email only delivers to members of your Supabase team and allows about 2 emails an hour, so players would never get their confirmation email. Before inviting players, set up your own SMTP in **SMTP Settings** (under Authentication, then Emails). Two quick free options:
- **Gmail:** host `smtp.gmail.com`, port `587`, user = your Gmail address, password = a Google *app password* (in your Google Account under Security, 2-Step Verification, App passwords).
- **Brevo:** free plan, verify a sender address, then use the SMTP host, login and key from Brevo's SMTP & API page.

Also set **Site URL** (under Authentication, then URL Configuration) to your Vercel URL (step 4), and add the same URL under **Redirect URLs**. Confirmation and password-reset links point there.

Keep **Confirm email** switched on (under Authentication, Providers, Email). Accounts are linked to players by email, and confirmation is what proves the person owns that email.

### 3. Make the coach account
In the SQL Editor:
```sql
select public.create_coach('hassouniko259@yahoo.com', 'Hassan Hamdy');
```
This creates the coach with Hassan's level test and a short starter list of review options (all editable in Settings). Then the coach opens the app, taps **Create an account** with that email, confirms it, and signs in.

The desk (front desk staff) is a third side of the app, one per padel **provider** (e.g. "JPadel"). A provider owns **places**, each with its own courts, opening hours and calendar. Create a desk login with `select public.add_venue_admin('their@email.com', 'JPadel');` in the SQL editor (the provider and its first place are created if new); add `, 'Oerlikon'` as a third argument for an admin who only sees one place. They then sign up with that email. A login that is also a coach or player gets a Coach / Player / Desk switch at the top. The desk sees every court of a place for a day, rents courts to walk-in customers, asks coaches to move sessions, adds coaches to the provider (a coach already on Bandeja gets an invitation to accept; a coach may work for several providers and picks the place when adding each session), and shapes its places on the Places page (name, opening hours, courts). Tournaments is a placeholder.

Only the first coach is made this way. Further coaches are invited by an existing coach from the **Coaches** page in Settings (name + email, then a message to send them). Each coach gets a separate calendar, players and groups. One email is either a coach or a player, and a player belongs to one coach.

### 4. Deploy on Vercel
1. On vercel.com, choose **Add New**, then **Project**, and import this GitHub repo. Framework preset: **Vite** (detected).
2. Environment variables:
   - `VITE_SUPABASE_URL` = `https://xihmbuhkqcdqafdqarxe.supabase.co`
   - `VITE_SUPABASE_ANON_KEY` = the anon key from the API page of the Supabase Project Settings
3. Deploy. Every push to `main` redeploys.

### 5. (Optional) an admin login for testing
A second login that can act as the coach, without the coach's password. In the SQL Editor:
```sql
select public.add_coach_admin('hassouniko259@yahoo.com', 'you@example.com');
```
If the coach also adds that same email as a player, the app shows a **Coach / Player** switch in the top bar so you can test both sides from one account.

## Adding players
As the coach, open Players and tap **Add player** (name + email). The app gives you an invite message to send by WhatsApp. The player opens the link, taps **Create an account** with that exact email, confirms it, and lands in their account. If they signed up before you added them, they're linked as soon as you add them.

## Install on a phone
- **iPhone (Safari):** tap Share, then **Add to Home Screen**.
- **Android (Chrome):** open the menu, then tap **Install app**.

## Develop locally
```bash
cp .env.example .env   # fill in the two values
npm install
npm run dev
```

## How it's built
- `supabase/migrations/0011_availability.sql` adds the `court_busy_times` view. It lists the taken times per court without names, for the Courts timetable that coaches and players open before booking.
- `supabase/migrations/0012_overlaps.sql` stops sessions from overlapping.
  - A coach can never have two overlapping sessions, whatever the court.
  - Every session has a court. The database picks a free one when none is given, and it places old court-less sessions.
  - Deleting a slot tells the players ("no longer offered" / "was cancelled") and keeps their requests as declined.
  - The desk can't propose a move onto a time the coach already has.
- `supabase/migrations/0013_signup_link.sql` fixes sign-up for players added by their coach. 0005 had blocked the account-linking trigger.
- `supabase/migrations/0017_tournaments.sql` is tournaments, part 1. Scores, closing and rankings come in part 2.
  - New tables: `competitors`, `tournaments`, `divisions`, `entries`, `matches` and `tournament_blocks`. Providers get `providers.country/city`.
  - A competitor is one profile per person, with a short ID like `AMI-204` and a rating in points. The rating is seeded from the level test as `1000 + (level − 3) × 150`, or 1000 without a test.
  - Desk only: `create_tournament`, `update_tournament`, `publish_tournament`, `close_registration`, `delete_tournament` and `generate_matches`. `generate_matches` builds a round robin per division, schedules it on the chosen courts and days, and blocks those times in `court_busy`.
  - Players: `ensure_competitor`, `find_competitor`, `register_pair`, `answer_entry` and `withdraw_entry`. `register_pair` takes the partner by ID, holds the entry for 48 hours, and checks a floor per player and a ceiling on the pair's average.
- `supabase/migrations/0023_qa_fixes.sql` holds the fixes from the QA pass.
  - Desks read only the players and requests of their own provider.
  - `booking_requests.place_id` and `request_session(..., p_court, p_place)` are checked against the place's hours.
  - `accept_requests` keeps the session at the player's provider and uses the requested place.
  - Deleting a booked session cancels its request. Removing a coach declines their open requests at that provider.
  - Walkover notices name the winners.
  - `rename_skill` follows paused tests.
  - `assessments.balls` and `test_drafts.balls` remember how many balls the coach fed.
  - Player cards stop at the player's provider.
- `supabase/migrations/0021_test_quality.sql` and `0022_test_balls.sql` change the level test. The coach gives one quality tap per block (weak, ok, good) and sets the balls per block.
- `supabase/migrations/0020_provider_signup.sql` lets a club register itself.
  - `register_provider(name, country, city)` makes the signed-in person, who must have no other role, the main admin.
  - `places.address` is set with `set_place_address`.
  - The main admin calls `invite_place_desk(place, email)` and `remove_place_desk(admin)`. `is_main_admin()` checks the role.
  - Place desks see only their place. The main admin picks a place or all of them at the top of the desk.
- `supabase/migrations/0019_player_provider.sql` ties a player to one provider.
  - The coach picks `players.provider_id` when adding the player and can change it on the player's page.
  - The player sees only that provider's places, courts and offered times.
  - A request for a new time may name a court (`booking_requests.court_id`, `request_session(..., p_court)`). The coach's accept uses that court unless the coach picks another court or place.
  - If someone else took the court in the meantime, the accept fails and names the court.
- `supabase/migrations/0018_scores.sql` is tournaments, part 2.
  - Players call `report_score`, which checks the score against the format: sets, games, tie-break, and a super tie-break in a deciding set. The other pair calls `confirm_score` or disputes it.
  - The desk calls `set_score` with a score, a walkover for one pair, or a void.
  - `close_tournament` freezes every player's current rating and applies the Elo change of each confirmed or walkover match. It writes `rating_events` (before, after and delta per player per match, readable only by their owner) and updates `competitors`.
  - `tournament_deltas` feeds the results table. `country_ranking` and `my_rank` feed the rankings.
- `supabase/migrations/0016_providers.sql` adds providers and places.
  - New tables: `providers`, `places` (with opening hours) and `provider_coaches`.
  - Courts belong to a place. Desk admins belong to a provider, and optionally to one place: `add_venue_admin(email, provider, place)`.
  - Desk only: `add_coach_to_provider`, `remove_coach_from_provider`, `add_place`, `rename_place`, `set_place_hours`, `add_court`, `rename_court` and `remove_court`. `remove_coach_from_provider` cancels the coach's upcoming sessions on the provider's courts and tells the players.
  - Coaches call `accept_provider` or `decline_provider`.
  - New sessions and rentals must fit the place's hours.
  - `accept_requests` becomes `accept_requests(p_ids, p_court, p_place)`.
  - Coach referrals are removed.
  - Everything existing moves into one provider and place named "Bandeja". Rename them on the desk Places page.
- `supabase/migrations/0015_test_drafts.sql` adds `test_drafts`. It keeps an unfinished level test per player, for the coach only. The Players screen shows it as "Level test for … not finished" with Continue / Discard.
- `supabase/migrations/0014_ticks.sql` adds `coach_ticks`, one row per coach that the coach's players may read. Triggers bump it on every calendar change, so players get live updates for changes made by other players. Realtime only delivers rows the subscriber can read.
- `supabase/migrations/0010_moves.sql` adds `moves`. The desk proposes a new day, time or court for a session, and the coach accepts or declines (`propose_move`, `answer_move`, `cancel_move`). Players get a `moved` notice.
- `supabase/migrations/0009_courts.sql` adds five courts, `slots.court_id`, `rentals` (walk-in customers, desk only), one clash rule per court (`court_busy`), and `accept_requests(p_ids, p_court)`.
- `supabase/migrations/0008_desk.sql` adds the desk role: `venue_admins`, `is_venue_admin()`, and read policies for coaches, players and sessions (never reviews or notes). The desk may invite coaches. Add a desk admin with `select public.add_venue_admin('desk@email.com');` in the SQL editor.
- `supabase/migrations/0007_shared_courts.sql` is superseded by 0009, which drops its per-coach rule.
- `supabase/migrations/0006_realtime.sql` adds the app's tables to the Realtime publication, so open apps reload within a second of a change.
- `supabase/migrations/0005_own_name_photos.sql` lets players choose their own photo and their own name (`own_name`, what other players see). The coach's label stays `name`.
- `supabase/migrations/0004_coach_referrals.sql` adds `invite_coach`, the one-role-per-email rule on `players`, and the `invited_coaches` view.
- `supabase/migrations/0003_requests.sql` adds request-based booking, open group sessions, and the `notifications` table.
  - Players request a slot. The coach confirms one request per slot and the app tells the others.
  - Players can join an open group session, or the coach can fill it.
  - Only those functions write to `notifications`.
- `supabase/migrations/0002_admins.sql` adds `coach_admins`, extra logins that act as a coach (see step 5).
- `supabase/migrations/0001_init.sql` creates the tables, row level security, booking functions (`book_slot`, `request_session`, `respond_invite`, `accept_requests`, `release_slots`), account linking, and photo storage rules.
  - The database enforces booking limits, party size (3 players, the coach is the 4th), and the off-day rule. The screens are not the only check.
  - Coach-only notes live in `review_private`, which players can never read.
  - Players see other players only as name + photo through the `player_cards` view: everyone of the same coach who allows invites, plus people in a shared session.
- `supabase/tests/` holds stubs and behaviour tests that run on plain Postgres, e.g. a `postgres:16` Docker container.
  `supabase/tests/fresh.sh <test>.sql` recreates a database in a `bandeja_pg` container (`docker run -d --name bandeja_pg -e POSTGRES_PASSWORD=pg postgres:16`), applies the stubs and every migration, and runs `rls_test.sql`, `admins_test.sql`, `requests_test.sql`, `coaches_test.sql`, `names_test.sql`, `courts_test.sql`, `desk_test.sql`, `moves_test.sql`, `overlap_test.sql`, `ticks_test.sql`, `drafts_test.sql`, `providers_test.sql` or `tournaments_test.sql`. The expected results are in the comments.
- `src/lib/store.tsx` loads everything the signed-in person may see, and `src/lib/derive.ts` combines it.
- `src/coach/*` and `src/player/*` are the two sides of the app. `src/styles.css` holds the design tokens and the dark and light themes.

### Rules for changes (for Claude Code too)
- Every new table: `enable row level security`, write its policies, and add `grant select, insert, update, delete on public.<table> to authenticated;` (tables are not exposed automatically).
- Every new function the app calls: `grant execute on function ... to authenticated;` and never to `anon`.
- Anything players must not be able to bypass belongs in a database function, not only in the UI.

## Not in this first version
- Delivering notifications by email or push. They are stored in the `notifications` table and shown in the app (under Updates on Home); sending them out still needs a mail service and a server function. The player settings already store the preferences.
- Players changing their own login email (ask the coach).
- Payments.

## Tournaments

A provider's desk creates a tournament at one of its places: days, hours, courts, match length and format, a registration deadline, and divisions as point bands (each player needs the floor, the pair's average must be under the ceiling). Once published, every player and coach in the provider's country sees it on their Tournaments tab, gets a player ID (e.g. `AMI-204`) and a rating, and registers as a pair by entering the partner's ID; the partner has 48 hours to accept or the entry is dropped. An invitation binds nobody until it is accepted: it never blocks the invited player, pending pairs take no spot, and spots go to the first pairs that accept. When registration closes, "Generate matches" builds a round robin per division, schedules it on the courts and blocks those times for sessions and rentals.

Ratings are doubles Elo: a pair's strength is the average of its players; `expected = 1 / (1 + 10^((opponents − us) / 400))`, `change = K × margin × (result − expected)` with K 32 for the first ten matches then 20 and margin 1.0–1.5 by games difference. Points move only through tournament results.

After a match either pair enters the score on the Tournaments tab; the other pair confirms it or disputes it, and a dispute goes to the desk, which can set any score, a walkover or a void. When every match has a score the desk closes the tournament: points are computed from the ratings as they stood at that moment (so match order does not matter), every player gets a result notice and a point on their rating curve, and the standings per division show each player's change. The Tournaments tab also shows the top 100 of the player's country and their own rank.

