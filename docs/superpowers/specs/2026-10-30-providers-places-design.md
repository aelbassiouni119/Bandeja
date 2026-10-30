# Providers and places — design

Status: draft for Amin's review. Supersedes the coach-referrals design (2026-10-27).

## Why

Bandeja is going to serve several padel providers. A provider (for example "JPadel") runs one or
more places (for example "JPadel Oerlikon", "JPadel Altstetten"). Each place has its own courts,
opening hours and calendar. The provider's desk decides who coaches for it; coaches add their own
players. A coach may work for more than one provider and picks the place for each training.
Nothing from one provider shows up at another.

## Words

- **Provider**: the business. Has a desk (its admins), coaches and places. In the UI it is just its
  name ("JPadel").
- **Place**: one location of a provider with its own courts and opening hours. In the UI: "place".
- **Desk**: the provider's admins. An admin belongs to the provider and may be tied to one place:
  then they see only that place. An admin with no place sees every place of the provider.

## What changes for people

**Desk** is the top of the tree.
- Amin creates providers and their first admin in the SQL editor (as `add_venue_admin` today). A
  request flow may come later; not in this round.
- **Places page** (new): the desk adds a place (name), sets its opening hours (open and close time,
  same every day in this round) and its courts (add, rename, remove). A court with future sessions
  or rentals cannot be removed; the desk is told how many.
- **Courts page**: a place picker at the top (title "Oerlikon ⌄", same control as the coach's),
  hidden when the admin sees one place. The timetable runs from the place's open to close time.
- **Place-tied admins** see only their place everywhere on the desk: its courts, rentals, moves and
  the sessions on its courts. The Places page shows only their place and they cannot add places.
  The Coaches page lists the provider's coaches (coaches belong to the provider, not a place) but
  "planned sessions" shows only sessions at their place.
- **Coaches page**: "Invite a coach" becomes **Add a coach** by email. If the email is new, the
  coach creates an account with it and lands linked to this provider (same as players today). If
  the email already belongs to a coach, that coach sees "JPadel added you. Accept?" in their app
  and nothing changes until they accept. The desk can **remove a coach** from the provider: their
  future sessions on the provider's courts are cancelled and the players in them are told (same
  notices as deleting a slot). "Invited by …" disappears.
- Everything the desk sees belongs to its provider: places, courts, rentals, moves, linked coaches,
  and in each coach's "planned sessions" list only the sessions on the provider's courts.

**Coach**
- Coach referrals are gone: no "Invite another coach" in Settings, no `invited_by`.
- With one place nothing looks different.
- With more than one provider, a provider control sits above the calendar ("JPadel ⌄"); tapping it
  opens a sheet listing the coach's providers. With more than one place at the selected provider,
  the calendar heading is the place name with a chevron ("Oerlikon ⌄"); tapping it opens a sheet
  listing that provider's places, each with its court count and the number of sessions there
  today. Each control is hidden when there is only one choice. Together they set the **selected
  place**.
- The calendar always shows all sessions wherever they are; with several places each session
  carries a small place tag.
- The selected place decides where new things go: the courts offered by Add slot, the start times
  offered (inside the place's opening hours), the Courts timetable, the court that an accepted
  off-day request gets, and the "Every court is taken" check.
- The selection is remembered per device (`localStorage`), defaulting to the first place of the
  provider that added the coach first.
- A pending "X added you" sits as a banner at the top of the coach app with Accept and Decline.
- Clash rules stay as they are: a coach cannot be in two places at once (`coach_busy` is
  coach-wide); courts clash per court.

**Player**
- Players belong to their coach, and through the coach to the coach's providers. A player invited
  by a JPadel coach can book that coach at any JPadel place.
- In this round the only visible change: a slot shows its place name next to the court when the
  coach has more than one place. The rest of the player side's place logic (place pick on off-day
  requests, filtering by place) is a separate discussion.

## Data

```
providers         id, name, created_at
places            id, provider_id → providers, name, timezone (default Europe/Zurich),
                  open_time (default 06:00), close_time (default 23:00), position, created_at
courts            + place_id not null → places; keep name; + position
venue_admins      → renamed provider_admins; + provider_id not null → providers;
                  + place_id null → places (null = whole provider)
provider_coaches  provider_id, coach_id, status ('invited' | 'active'), added_by (provider_admins.id,
                  null if by SQL), created_at; primary key (provider_id, coach_id)
coaches           − invited_by
slots, rentals    unchanged; a session's place is its court's place, its provider the place's provider
```

- A new coach added by the desk gets a `coaches` row (as `invite_coach` creates one today) and an
  `active` link, because they are new and this is their only provider.
- An existing coach added by a second provider gets an `invited` link. `accept_provider` makes it
  `active`; `decline_provider` deletes it.
- Removing a coach deletes the link; the function cancels their future sessions on the provider's
  courts through the existing slot-deletion path (notices included).
- Removing a court is refused while it has future sessions or rentals.
- Opening hours are per place, the same every day. Existing slots outside the hours are left
  alone; only new ones are checked (trigger on `slots` and `rentals`: start inside hours and end
  not after close).

### Access (RLS and functions)

- `my_provider_ids()`: providers where the caller is an admin. `my_place_ids()`: the places the
  caller administers (the one on their admin row, or all places of the provider when it is null).
  `is_venue_admin()` stays as "admin of at least one provider" so nothing else breaks. Every desk
  policy that says `is_venue_admin()` today becomes "row belongs to a place in `my_place_ids()`"
  (places, courts, rentals, moves, slots on those courts) or "coach linked to a provider in
  `my_provider_ids()`" (coaches, players, provider_coaches). Adding places and coaches needs a
  provider-wide admin; place functions need the place in `my_place_ids()`.
- `my_coach_provider_ids()`: providers the caller's coach accounts are linked to (active). Coaches
  read `providers`, `places`, `courts` and their own `provider_coaches` rows for those. Players read
  `providers`, `places` and `courts` of their coach's providers.
- Desk-only functions, each checking the provider is in `my_provider_ids()`:
  `add_coach_to_provider(p_provider, p_email, p_name)` (replaces `invite_coach`),
  `remove_coach_from_provider(p_provider, p_coach)`, `add_place(p_provider, p_name)`,
  `set_place_hours(p_place, p_open, p_close)`, `rename_place`, `add_court(p_place, p_name)`,
  `rename_court`, `remove_court(p_court)`.
- Coach-only: `accept_provider(p_provider)`, `decline_provider(p_provider)`.
- `fill_slot_court` (0012) picks a free court **in the slot's place**. Slot inserts carry a
  `court_id` (as today) whose place is the selected one; `accept_requests` gets a `p_place`
  argument instead of `p_court` doing the choosing, and the trigger takes the first free court of
  that place.
- `propose_move` and rentals already work by court; they also check the court's provider is the
  caller's.
- Grants: `select` on `providers`, `places`, `provider_coaches` to `authenticated`; writes only
  through functions. Nothing to `anon`.

### Migration (one file, 0015)

1. Create `providers`; insert "Bandeja". Create `places`; insert "Bandeja" under it with the
   default hours.
2. Add `place_id` to `courts`, set every row to that place, `not null`. Rename `venue_admins` to
   `provider_admins`, add `provider_id`, fill, `not null`. Keep a view `venue_admins` only if the
   app still reads it at that point (it should not after this round).
3. Create `provider_coaches`; insert an `active` link for every existing coach.
4. Drop `coaches.invited_by`, both `invite_coach` definitions and the referral view/function from
   0004.
5. Rewrite desk policies to be provider-scoped; add the functions and the hours trigger; publish
   the new tables to realtime; add `tick_coach` triggers on `provider_coaches`.

### Tests

`providers_test.sql` on the local Postgres:
- Desk A adds a new coach (link active) and an existing coach of provider B (invited). Before
  accepting, A sees none of the coach's B sessions and the coach's app shows the invitation. After
  `accept_provider` the coach can add slots at A and B; a slot at A and a slot at B at the same
  time is refused by `coach_busy`.
- Desk B cannot read A's places, courts, rentals, moves or coaches. `add_coach_to_provider` and
  `add_place` refuse a provider the caller does not administer.
- A place-tied admin of A reads only their place's courts, rentals, moves and sessions, cannot
  rent a court at A's other place, and cannot add a place or a coach.
- Removing a coach cancels only their future sessions on A's courts, notifies the players, leaves
  their B sessions alone.
- A court with a future session cannot be removed; one without can. A slot starting before the
  place opens or ending after it closes is refused; an existing one outside the hours survives a
  hours change.
- `accept_requests` with `p_place` gives the slot a free court in that place only.

## UI

- `src/lib/types.ts`: `Provider`, `Place`, `ProviderCoach`; `Court` gets `place_id`, `position`.
- `src/lib/store.tsx`: coach data loads providers, places, courts and links; `selectedPlace` in
  context with a setter persisted to `localStorage`; desk data loads its provider, its places
  (`my_place_ids()`) and their courts (a desk admin with several providers is out of scope: first
  one wins).
- `src/ui/kit.tsx`: `PickTitle` (a name with a chevron when there is more than one choice) opening
  a sheet of choices with a line of detail each. Used three times: the coach's provider control,
  the coach's place heading, the desk Courts page heading.
- `src/coach/Calendar.tsx`: provider control above the heading (when >1 provider), `PickTitle` as
  the heading (when >1 place at that provider); place tag on sessions when >1 place overall; Add
  slot offers the selected place's courts and only start times inside its hours.
- Courts timetable (coach and player): the selected place's courts and hours.
- Pending provider invitation → banner with Accept / Decline.
- `src/coach/Settings.tsx`: remove the Invite another coach panel; add "Where you coach" list.
- `src/desk/DeskApp.tsx`: new Places page; Coaches page "Add a coach", Remove with a confirm sheet
  that states how many future sessions get cancelled; Courts page gets `PlaceTitle` and uses the
  place's hours for its rows.
- `src/player/Book.tsx`: place name next to the court when the coach has more than one place.
- Welcome slides: slide 6 sentence and the desk role card stay true. No change.

## Out of scope

Provider self-registration, desk admins of several providers, admins tied to several places (one
or all), per-weekday opening hours,
player-side place logic, a coach "home" place marker.
