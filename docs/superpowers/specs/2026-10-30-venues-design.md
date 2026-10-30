# Venues — design

Status: draft for Amin's review. Supersedes the coach-referrals design (2026-10-27).

## Why

Bandeja is going to serve several padel places. Each place has its own desk, courts, coaches and
players, and nothing from one place may show up at another. The desk, not other coaches, decides
who coaches at a place. A coach may coach at more than one place and needs to switch between them
without leaving the app.

## What changes for people

**Venue admin (desk)** is the top of the tree.
- Amin creates venues and their first admin in the SQL editor (as `add_venue_admin` today). A
  request flow may come later; not in this round.
- The desk's Coaches page gets **Add a coach** by email. If the email is new, the coach creates an
  account with it and lands linked to this venue (same as players today). If the email already
  belongs to a coach, that coach sees "Padel X added you. Accept?" in their app and nothing changes
  until they accept.
- The desk can **remove a coach** from its venue. Their future sessions on this venue's courts are
  cancelled and the players in them are told (same wording path as deleting a slot).
- Everything the desk sees is this venue's: its courts, its rentals, its moves, the coaches linked
  to it, and only the sessions on its courts in each coach's "planned sessions" list.

**Coach**
- Coach referrals are gone: no "Invite another coach" in Settings, no `invited_by`, no "invited by
  …" on the desk.
- With one venue nothing looks different.
- With several, the calendar heading is the venue name with a chevron ("Padel Zürich ⌄"). Tapping
  it opens a sheet listing the coach's venues, each with its court count and the number of sessions
  there today. Picking one changes the heading and the *selected venue*.
- The calendar always shows all sessions wherever they are; with several venues each session
  carries a small venue tag.
- The selected venue decides where new things go: the courts offered by Add slot, the Courts
  timetable, the court that an accepted off-day request gets, and the "Every court is taken"
  check.
- The selection is remembered per device (`localStorage`), defaulting to the venue that added the
  coach first.
- The clash rule stays coach-wide: a coach cannot be in two places at once, so `coach_busy`
  already does the right thing across venues.

**Player**
- Unchanged in this round. Slots whose coach has more than one venue show the venue name next to
  the court. The player side's venue logic (which venues a player can book at, venue pick on
  off-day requests) is a separate discussion.

## Data

```
venues          id, name, timezone (default Europe/Zurich), created_at
venue_coaches   venue_id, coach_id, status ('invited' | 'active'), added_by (venue_admins.id, null if by SQL), created_at
                primary key (venue_id, coach_id)
courts          + venue_id not null → venues
venue_admins    + venue_id not null → venues
coaches         − invited_by
slots           unchanged; a session's venue is its court's venue
```

- A new coach added by the desk gets a `coaches` row (as `invite_coach` creates one today) and an
  `active` link, because they are new and the venue is their only one.
- An existing coach added by a second venue gets an `invited` link. `accept_venue` makes it
  `active`; `decline_venue` deletes it.
- Removing a coach deletes the link; a trigger cancels their future sessions on that venue's
  courts via the existing slot-deletion path.

### Access (RLS and functions)

- `my_venue_ids()`: venues where the caller is an admin. `is_venue_admin()` keeps working and means
  "admin of at least one venue". Every desk policy that now says `is_venue_admin()` becomes
  `venue_id in (select my_venue_ids())`, directly or through the court or coach.
- Coaches read `venues` and `venue_coaches` for their own links; the desk reads them for its venue.
  `courts_read` becomes: courts of a venue I am linked to, or that my coach is linked to (players),
  or that I administer.
- `add_coach_to_venue(p_venue, p_email, p_name)`: desk only, for its own venue; replaces
  `invite_coach`. `remove_coach_from_venue(p_venue, p_coach)`: desk only.
- `accept_venue(p_venue)` / `decline_venue(p_venue)`: the coach only.
- `fill_slot_court` (0012) picks a court from the slot's venue. The slot insert and
  `accept_requests` pass the selected venue's court or venue id; the trigger reads the venue from
  the court when given, else from a new `p_venue` argument to `accept_requests`.
- `propose_move` and rentals already work by court; they check that the court is in the desk's
  venue.
- Grants: `select` on `venues`, `venue_coaches` to `authenticated`; writes only through functions.
  Nothing to `anon`.

### Migration (one file, 0015)

1. Create `venues`; insert one row "Bandeja" (name to be edited by Amin later).
2. Add `venue_id` to `courts` and `venue_admins`, set every row to that venue, then `not null`.
3. Create `venue_coaches`; insert an `active` link for every existing coach.
4. Drop `coaches.invited_by`, `invite_coach`, the referral view/function from 0004 and the desk
   variant from 0008.
5. Rewrite desk policies to be venue-scoped; add the new functions; publish the new tables to
   realtime; add `tick_coach` triggers on `venue_coaches`.

### Tests

`venues_test.sql` on the local Postgres: a desk at venue A adds a new coach (linked active) and an
existing coach of venue B (invited; A sees nothing of the coach's B sessions; after `accept_venue`
the coach's calendar covers both; a slot at A and a slot at B at the same time is refused by
`coach_busy`); a desk at B cannot read A's courts, rentals, moves or coaches; removing a coach
cancels only their future sessions on A's courts and notifies the players; `add_coach_to_venue`
refuses a venue the caller does not administer.

## UI

- `src/lib/types.ts`: `Venue`, `VenueCoach`; `Court` gets `venue_id`.
- `src/lib/store.tsx`: coach data loads venues + links; `selectedVenue` in context with a setter
  persisted to `localStorage`; desk data loads its venue (first of `my_venue_ids()`; a desk admin
  with several venues is out of scope).
- `src/coach/Calendar.tsx`: heading → `VenueTitle` (name + chevron when >1 venue) opening
  `VenueSheet`; venue tag on sessions when >1; Add slot courts filtered by selected venue.
- `src/coach/Availability` / Courts timetable: filtered by selected venue.
- Pending venue invitation → banner at the top of the coach app with Accept / Decline.
- `src/coach/Settings.tsx`: remove the Invite another coach panel; add "Your venues" list.
- `src/desk/DeskApp.tsx`: "Invite a coach" → "Add a coach"; remove "invited by"; Remove button per
  coach with a confirm sheet stating how many future sessions will be cancelled.
- `src/player/Book.tsx`: venue name next to the court when the coach has >1 venues.
- Welcome slides copy: coach hint "Create an account or sign in with the email you were invited
  with." still true; desk slide unchanged. No change.

## Out of scope

Venue self-registration, desk admins with several venues, venue-level settings (opening hours),
player-side venue logic, coach "home" venue marker.
