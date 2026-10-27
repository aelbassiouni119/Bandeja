# Desk (venue admin) — design

**Goal:** A third role for the people at the front desk: see every court, rent courts to walk-in customers, move coaching sessions with the coach's consent, invite and list coaches, list all customers. Tournaments is a placeholder.

**Decisions (from the discussion)**
- Only the maintainer's email is a venue admin for now, inserted with a SQL-editor function. Request/approval flow: later.
- Coaches pick the court when adding a slot. Five courts.
- Session moves need the coach's acceptance only; players are informed after.
- Rentals record name, phone, court, time, length, paid yes/no, note. No account for the renter.
- Moving a player between coaches: **not now** (handoff note: decide what happens to history and open bookings).

## Part 1 — role and Desk view (migration 0008)
- `venue_admins (id, email unique lower, user_id unique null, created_at)`; RLS: a venue admin may read the table; nobody writes from the app. `link_auth_user` and an insert trigger link `user_id` by confirmed email (same as coach_admins). SQL-editor only: `add_venue_admin(p_email)`.
- `is_venue_admin() returns boolean` (stable, security definer, granted): true when a row has `user_id = auth.uid()`.
- Desk reads: policies `..._desk_read` on `coaches` (all rows), `players` (all rows), `slots`, `slot_party`, `booking_requests`, `request_party`, `groups`, `group_members`, `work_days` using `is_venue_admin()`. No desk policies on `reviews`, `review_private`, `assessments`, `level_history`, `asks`, `notifications`.
- `invite_coach`: a venue admin may call it; `invited_by` is null then. `invited_coaches` view unchanged (desk lists all coaches directly from `coaches`).
- App: `View = 'coach' | 'player' | 'desk'`; `loadData` with `view = 'desk'` loads coaches, players (all), courts, slots (from 4 weeks back), slot_party, rentals (Part 2), moves (Part 3); `Data.isDesk`, `Data.canSwitch` becomes a list of available views. Shell switch shows up to three segments: Coach / Player / Desk, only those available.
- `src/desk/DeskApp.tsx` with routes: `/calendar` (Part 2; in Part 1 a placeholder "Coming in the next step"), `/coaches`, `/customers`, `/tournaments` (Coming soon), `/settings` (account + appearance).
- Coaches page: name, email, Signed up / Not yet, player count, invited by; Invite a coach form (name + email → `invite_coach` → share sheet with the coach invite text signed "the Bandeja desk").
- Customers page: all players, grouped by coach, search by name; name shown is the coach's label with "goes by" when set. Read only.

## Part 2 — courts, rentals, desk calendar (migration 0009)
- `courts` already exists (0007). Seed five rows "Court 1".."Court 5" in the migration if the table is empty. `courts_read` policy exists.
- `slots.court_id uuid null references courts`. `coaches.last_court_id` for the picker default.
- `rentals (id, court_id, day, start_time, duration 30..240, name, phone null, paid bool default false, note null, created_by uuid, created_at)`; RLS: desk full access; coaches may read (to see why a court is busy); players nothing.
- Clash rule replaces 0007's coach-group rule: `court_busy(p_court, p_day, p_start, p_duration, p_exclude_slot, p_exclude_rental) returns text` ("Hassan's session" / "a rental"); triggers on `slots` (status open/booked and court_id not null) and `rentals`. Drop `guard_slot_court`, `guard_request_court`, `court_clash`; `coaches.court_id` is dropped (nobody uses it; it was never switched on).
- Coach app: Add slot gets a court picker (defaults to `last_court_id` or Court 1); the request-confirm sheet for off-calendar requests asks for the court; `accept_requests(p_ids, p_court)`; slot rows show the court name; player's upcoming sessions show the court.
- Desk calendar: day picker, five columns (courts), rows 07:00–23:00 in 30-min steps. Coach sessions: coach first name + players; rentals: renter name, "unpaid" marker. Tap empty cell → Add rental sheet (name, phone, length, paid). Tap rental → edit/delete. Tap session → Part 3 move sheet. Unplaced coach sessions (no court) list under the grid.

## Part 3 — session moves (migration 0010)
- `moves (id, slot_id, coach_id, to_day, to_time, to_court_id, status open|accepted|declined|cancelled, note, created_by, created_at, answered_at)`; one open move per slot.
- Desk: `propose_move(p_slot, p_day, p_time, p_court, p_note)` (desk only; checks the target is free with `court_busy`). Coach: `answer_move(p_id, p_accept)` (coach of the slot only): on accept the slot is updated (day, start_time, court_id) and every player in it gets a `moved` notification "Your session with Hassan moved to Tue 3 Nov, 18:00, Court 3"; on decline the move is marked declined. Desk: `cancel_move`.
- Coach app: a banner on Calendar for each open move with Accept / Decline. Desk: open moves badge; the session shows "Move pending".
- Notification kind `moved`.

## Not now
Player transfer between coaches (handoff note), request-to-become-admin flow, tournaments, desk creating coaching sessions, payments beyond a paid flag.
