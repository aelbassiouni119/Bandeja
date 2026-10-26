# Request-based booking, open group sessions, in-app notifications

Date: 2026-10-26. Status: approved in conversation, implementation pending.

## Goal
Hassan confirms every booking. Players request times; he accepts one request per slot. Everyone else who wanted that slot
is told it's gone. Group sessions can be filled by players themselves or by Hassan, and the calendar shows who's in and
how many seats are left. Players can invite any of Hassan's players, not only group mates.

## Decisions (from the conversation)
- Request-then-accept replaces instant booking everywhere. No per-coach switch.
- A session holds at most 3 players; the coach is the 4th on court. "Me and others" allows up to 2 others.
- Every player of the same coach may see every other player (name + photo only) who has "allow invites" on. Players who
  switch it off are not listed and cannot be invited, but can still be added as a guest by name.
- Open group requests are visible to all players, who may join a free seat. Hassan may also assign players. He confirms
  the final session.
- A requester can cancel their own request while it is open. That removes it from Hassan's view too.
- Notifications are in-app only for now. Email and push delivery are future work (README "Not in this first version").

## Data model (migration `0003_requests.sql`)
### booking_requests
- `slot_id uuid null` → `slots(id)`: set when the request is for an offered slot; null for an off-day request.
- `status` gains `cancelled`; existing values `open`, `accepted`, `declined` keep their meaning.
- `seats int not null default 1 check (seats between 1 and 3)`: for group requests, how many players the session should
  have in total (requester + others). Lets a player open a group request with nobody in mind ("2 or 3 of us").
- `decline_reason text null`: `filled` (slot went to someone else) or `coach` (declined by hand).
- Index on `(slot_id)`.

### slots
- Status values unchanged (`draft`, `open`, `booked`). `open` now means "offered, waiting for requests". The app no longer
  books an open slot directly; `book_slot` is dropped.
- `request_id` already exists; set when the slot is booked through a request.

### notifications (new)
```
id uuid pk, coach_id uuid, player_id uuid, kind text, text text, ref_kind text null, ref_id uuid null,
read_at timestamptz null, created_at timestamptz default now()
```
kinds: `confirmed`, `filled`, `invite`, `invite_answer`, `cancelled`, `group_joined`, `group_confirmed`, `declined`.
RLS: a player reads and updates (read_at only, enforced by trigger) their own rows; the coach reads all of theirs.
Rows are inserted only by SECURITY DEFINER functions. Grant select, update to authenticated.

### Visibility
`can_see_player(pid)` becomes: same coach and `allow_invites`, or any of the existing reasons (self, shared session,
group mate, coach). `my_mates()` becomes "all players of my coach with allow_invites, except me".

## Functions
All SECURITY DEFINER with explicit caller checks, as today.
- `request_session(p_coach, p_day, p_time, p_kind, p_party, p_guests, p_slot uuid default null, p_seats int default 1)`
  - with `p_slot`: slot must belong to the coach, be `open`, in the future; day/time are taken from the slot; one open
    request per player per slot.
  - without: the off-day rules as today.
  - party: `check_party` allows 2 others total (party + guests). `p_seats` only for group; must be ≥ 1 + party + guests.
  - inserts `request_party` rows and an `invite` notification per invitee.
- `cancel_request(p_id)`: requester only, status `open` → `cancelled`; `cancelled` notification to party members who had
  joined.
- `respond_invite` unchanged in behaviour, plus an `invite_answer` notification to the requester.
- `join_group_request(p_id)`: caller is a player of the coach, request is `open` group with a free seat
  (joined party + guests + 1 < seats), caller not already in it, caller passes `check_limits`. Inserts `request_party`
  with status `joined` and notifies the requester (`group_joined`).
- `assign_to_request(p_id, p_player)`: coach only, same seat check, inserts `request_party` with status `joined`,
  `invite` notification to the player phrased as "Hassan added you to…".
- `accept_requests(p_ids)`: for each open request:
  - with `slot_id`: slot must still be `open`; set it to `booked`, `booked_by`, `guests`, `request_id`, copy party.
    Every other open request with the same `slot_id` → `declined`, `decline_reason = 'filled'`, and a `filled`
    notification to its requester and joined party.
  - without: today's behaviour (off-day minimum, create slot, work day).
  - `confirmed` notification to the requester and joined party (`group_confirmed` when kind = group).
- `decline_request(p_id)`: coach only, `declined` + `decline_reason = 'coach'`, `declined` notification.
- `mark_notifications_read(p_ids)`: owner only.
- `book_slot` is removed. `release_slots` unchanged.
- Grants: execute on the new functions to authenticated; revoke `book_slot`.

## Player app
- Book page sections, in order: Offered times (Request / "Requested" state, Cancel), Open group sessions (seat count,
  Join), Request another time (off-day form, now with "how many of us" for group), Your requests (with Cancel),
  Invitations (unchanged), Your upcoming sessions.
- Request sheet: "Just me" / "Me and others". Picker lists all visible players (allow_invites) + guest names, max 2 others.
  Guest present → line "Tell Hassan who's coming." Group with no one picked → "How many players?" 2 / 3.
- Home: Notifications panel at the top (unread first, tap marks read). Home tab badge = unread count.
- Store loads `notifications` for the player; derive helpers for unread count.

## Coach app
- Calendar day view: an offered slot shows "n requests". Tapping opens a sheet listing requests (requester, party,
  guests, seats) with Confirm and Decline per request. Confirming one closes the sheet.
- Group requests (offered or off-day) show members and "k of n", plus "Add player" picker (`assign_to_request`).
- Booked group slots show names and "k of n".
- Existing off-day request flow keeps working through the same sheet.

## Tests (`supabase/tests/requests_test.sql`, local Postgres)
- Two players request the same offered slot; coach accepts one → slot booked by them, other request `declined/filled`,
  notifications: `confirmed` to winner, `filled` to loser.
- Group request for 3 seats with one invitee; a third player joins; a fourth cannot (full).
- Party of 3 others rejected; 2 others accepted.
- Cancel: open request → cancelled, joined invitee notified, coach no longer sees it in open list.
- Visibility: a player with allow_invites off is not in another player's cards or mates.
- Players cannot insert notifications; cannot update anything but read_at.

## Out of scope
Email/push delivery, editing a request's time, waitlists.
