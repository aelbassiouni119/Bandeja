# Tournaments and ratings — design

Status: draft for Amin's review (3 Nov 2026).

## Why

National padel levels don't compare across countries and FIP points only cover the top. Bandeja gets
its own rating in points that moves only through tournament matches, so divisions balance themselves:
you need enough points to enter a high division and may not drop into a low one. Providers run the
tournaments from the desk with the draw, schedule and points handled by the app.

## Decisions taken with Amin

1. **Starting points** come from the coach's level test when the player has one, else 1000. Coaches start at
   1000. The seed is used once, when the profile is created; after that only tournament results move it.
2. **Division gating**: each player must be at or above the division floor; the pair's average must be at or
   below its ceiling.
3. **Format**: round robin inside each division. Pools and knockouts later.
4. **Generate matches** also assigns each match a court and start time and blocks those courts.
5. **Unplayed matches**: an admin marks a walkover (a win with margin 1.0) or voids the match (moves nobody).
6. **Scores** are entered by the players of the match and confirmed by the opponents; any admin of the hosting
   provider can enter, override, walkover or void.
7. **Region**: providers get a country and city; players inherit their country from their coach's provider
   until they set it. Tournaments are visible to everyone in the same country.
8. **Player IDs**: three letters from the name plus three digits, e.g. `AMI-204`, shown on the profile,
   searchable by exact ID only.
9. **Coaches** get a competitor profile on their first registration, like players.
10. **Fees** stay outside the app.

## Words

- **Profile** (`competitors`): one per signed-in person who has ever registered, player or coach. Holds the
  ID tag, name, country, rating, matches played.
- **Tournament**: run by one provider at one place on one or more days. Has divisions.
- **Division**: a rating band with a maximum number of pairs. Round robin among its pairs.
- **Entry**: a pair in a division. Created by one player naming a partner by ID; the partner accepts.
- **Match**: two entries, a round, a court, a day and a start time, a score.

## The rating

Doubles Elo. A pair's strength is the average of its two players' ratings as they were when the tournament
closed registration (the pre-tournament rating), so match order within the tournament does not matter.

```
expected = 1 / (1 + 10 ^ ((opponents − us) / 400))
margin   = 1 + 0.5 × |games won − games lost| / games played        -- 1.0 close, up to 1.5 for a sweep
change   = K × margin × (result − expected)                          -- result 1 win, 0 loss
K        = 32 while matches_played < 10, else 20
```

Both players of a pair move by the same `change`. Walkover: result 1/0 with margin 1.0. Void: no change.
At tournament close the app sums each player's changes over their matches, writes one `rating_events` row per
player per match (before, after, delta, match id) and updates `competitors.rating` and `matches_played`.
Ratings are rounded to integers for display, stored as numeric.

Seeding from the level test: `rating = 1000 + (level − 3) × 150`, no cap (level 1 → 700, level 3 → 1000,
level 5 → 1300, level 7 → 1600). The latest `players.level` at profile creation is used. Ratings are never
capped or floored afterwards either; they move only by match results.

## What people see

**Desk** (Tournaments page replaces the placeholder)
- List of the provider's tournaments by status: draft, open for registration, registration closed, matches
  generated, finished.
- **New tournament**: name; place (one of the provider's); days (one or several); daily start and end time;
  courts to use (of that place); match length in minutes (default 60); match format (best of 1 or 3 sets,
  games per set 6, tie-break at 6–6 yes/no); registration deadline; divisions: name, floor, ceiling, number of
  pairs (default 4). Save as draft or publish.
- A published tournament shows each division with its entries and open spots. A place-tied admin only sees
  tournaments at their place.
- **Generate matches** appears once registration is closed (deadline passed or closed by hand). It needs every
  division to have at least 2 accepted pairs; divisions with fewer are dropped with a notice to those pairs.
  It builds the round robin per division (Berger tables), then schedules: time slots = days × (start..end
  step match length) × courts; matches are placed slot by slot so that no pair plays twice in the same slot
  and divisions are interleaved; if there are more matches than slots the button refuses and says how many
  slots are missing. Each scheduled match blocks its court (`tournament_blocks`, counted by `court_busy` and
  `court_busy_times`), so sessions and rentals can't be put there.
- Match list per division with court, time, score state (waiting, reported by X, confirmed, walkover,
  void). The admin can enter or change any score, mark walkover or void.
- **Close tournament** appears when every match is confirmed, walkover or void. It calculates the points and
  shows a results table per division: wins, sets, games, rating change per player.

**Player and coach** (new Tournaments tab)
- **Upcoming**: tournaments in my country with open registration, newest deadline first, then ones I'm in.
  Each shows provider, place, days, divisions with floor/ceiling and open spots, my eligibility per division
  ("You need 1200 points", "Your rating is above 1100, pick a higher division").
- **Register**: pick a division, enter the partner's ID. The partner gets a notification and an entry in their
  Tournaments tab to accept or decline. The pair counts as entered once accepted; until then the pair's spot is held
  for 48 hours. If the partner declines or doesn't answer, the whole entry is dropped and the registering player
  is told, so they can register again with someone else. Nobody is ever paired with a stranger. Either player can withdraw before matches are generated; after that only the
  admin can (walkover / void).
- **My profile**: ID tag (with a copy button), rating, matches played, rating curve (reuse `LevelChart`),
  country and city (editable).
- **My matches**: for a tournament I'm in, each match with court and time; after playing, enter the score
  (sets, games); the opposing pair gets a notification and confirms or disputes; a dispute goes to the admin.
- **Rankings**: top 100 by rating in my country, with my own position below the list if I'm not in it.

## Data

```
competitors        id, user_id unique, tag unique (AAA-000), name, country, city, rating numeric, matches_played, created_at
rating_events      id, competitor_id, tournament_id, match_id, before, after, delta, created_at
providers          + country, + city
tournaments        id, provider_id, place_id, name, days date[], day_start time, day_end time, court_ids uuid[],
                   match_minutes, sets_best_of (1|3), games_per_set, tiebreak bool, registration_until timestamptz,
                   status ('draft','open','closed','generated','finished'), created_by, created_at
divisions          id, tournament_id, name, position, min_rating, max_rating, max_pairs
entries            id, division_id, p1 competitor, p2 competitor, status ('pending','accepted','declined','withdrawn'),
                   created_at, answered_at; unique (division_id, p1), unique (division_id, p2);
                   a competitor can be in at most one division of a tournament (trigger)
matches            id, tournament_id, division_id, round, entry_a, entry_b, court_id, day, start_time, duration,
                   status ('scheduled','reported','confirmed','walkover','void'), score jsonb ([[6,4],[3,6],[10,8]]),
                   winner entry null, reported_by competitor null, confirmed_by competitor null, note
tournament_blocks  tournament_id, court_id, day, start_time, duration   (one per scheduled match; cleared on void? no: the slot stays blocked)
```

Access
- `competitors`: a person reads their own row in full; everyone reads `tag, name, country, rating,
  matches_played` of everyone (`competitor_cards` view) — needed for rankings, partner lookup and opponents.
  Writes only through functions.
- `tournaments`, `divisions`: readable by everyone whose country matches the provider's (`status <> 'draft'`),
  and by the provider's desk in any status. Writes: desk only, through functions.
- `entries`: readable by the entrants, the division's other entrants once accepted, and the desk. Written
  through `register_pair`, `answer_entry`, `withdraw_entry`.
- `matches`, `tournament_blocks`: readable like tournaments. Written through `generate_matches`,
  `report_score`, `confirm_score`, `set_score` (desk), `close_tournament`.
- `court_busy` and `court_busy_times` include `tournament_blocks`.

Functions (SECURITY DEFINER, caller checks, grants to `authenticated` only)
- `ensure_competitor()` → id: creates my profile if missing (from my player row, else my coach row), seeds
  the rating, generates the tag (first three letters of the first name, upper-cased, padded with X; random
  three digits; retry on collision).
- `find_competitor(p_tag)` → card or null.
- `create_tournament(...)`, `update_tournament(...)` (draft or open only), `publish_tournament`,
  `close_registration`, `generate_matches(p_tournament)`, `set_score(p_match, p_score, p_status)`,
  `close_tournament(p_tournament)`: desk of the hosting provider; place-tied admins only for their place.
- `register_pair(p_division, p_partner_tag)`: checks registration open, both eligible, division not full, neither
  already in the tournament; creates the entry pending; notifies the partner.
- `answer_entry(p_entry, p_accept)`: partner only. `withdraw_entry(p_entry)`: either player, before generation.
- `report_score(p_match, p_score)`: a player of the match; `confirm_score(p_match, p_ok)`: a player of the other
  pair; a dispute sets `note` and leaves the match reported for the admin.
- `country_ranking(p_country, p_limit)`.

Notifications reuse `notify` with new kinds: `tourney_invite`, `tourney_answer`, `tourney_matches`,
`tourney_score`, `tourney_result`. Players get them in the app as today; coaches have no notification list yet, so
the coach side shows these on the Tournaments tab only.

## Tests

`tournaments_test.sql` on the local Postgres: profile seeding from level and at 1000; tag format and uniqueness;
visibility by country and by provider; registration gating (floor, ceiling by average, full division, already
in another division, closed registration); partner accept/decline and the 48-hour hold; generate: round-robin
count `n(n−1)/2` per division, no pair twice in a slot, blocks created and `court_busy` refuses a rental there,
refusal when slots are short; score flow report → confirm → close, dispute leaves it open, walkover and void;
rating maths against hand-computed values for a 2-pair division; a closed tournament cannot be re-closed; rating
changes use pre-tournament ratings.

## UI files

- `src/lib/types.ts`, `store.tsx`: competitors (me), tournaments in my country + mine, entries, matches,
  rankings loaded on the Tournaments tab only (own loader, not in the main `Data` object).
- `src/desk/Tournaments.tsx` (list, create/edit sheet, division panels, generate, scores, close).
- `src/shared/Tournaments.tsx` used by player and coach: upcoming, register sheet, my matches, score sheet,
  rankings, profile card. Coach app gets a Tournaments nav item; player app too.
- `src/desk/Places.tsx`: country and city on the provider (one small panel at the top).

## Out of scope now

Fees, pools and knockouts, world ranking, most-improved lists, FIP mapping, mixed or gender divisions,
seeding inside a division, rescheduling a single match by hand (void and re-generate instead), tournaments
across several places.

## Build order (two plans)

1. Profiles and ratings, countries, tournament creation, registration, generation and blocking.
2. Score flow, close and rating update, rankings, profile curve.
