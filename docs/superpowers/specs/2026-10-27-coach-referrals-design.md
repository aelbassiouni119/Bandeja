# Coach referrals — design

**Goal:** Let an existing coach add another coach by email, so new coaches get in without anyone editing the database. Each coach keeps a fully separate calendar, player list and groups.

**Decisions (from the discussion)**
- Referral only. No "request access" flow, no approval screen.
- Any coach can refer. The first coach is still created with `create_coach` in the SQL editor.
- One role per email. An email is either a coach or a player, and a player belongs to exactly one coach.

## Database — `supabase/migrations/0004_coach_referrals.sql`

- `coaches.invited_by uuid null references coaches(id) on delete set null`.
- `invite_coach(p_email text, p_name text) returns uuid`, SECURITY DEFINER, granted to `authenticated`.
  - Caller must be a coach (owner or admin, via `my_coach_ids()`); the first of their coach ids is the referrer.
  - Normalises the email (lower, trim) and requires a plausible address and a name of at least 2 characters.
  - Refuses if the email is already a coach: "That email is already a coach."
  - Refuses if the email is a player of any coach: "That email belongs to a player. One email is either a coach or a player."
  - Refuses if the email is a coach admin: "That email already helps run a coach account."
  - The referrer is the oldest coach account the login runs (same order the app uses).
- Trigger `guard_coach_update`: from the app (auth.uid() set) a coach cannot change `email`, `invited_by` or `user_id`: "Your email cannot be changed here." Account linking by Supabase Auth still works.
  - Inserts the coach with `invited_by`, links an existing confirmed auth user, calls `seed_coach_defaults`.
- Trigger `guard_player_email` before insert or update of email on `players`:
  - Refuses an email that is a coach: "That email belongs to a coach."
  - Refuses an email that is a player of another coach: "That player already has a coach."
- Policy `coaches_invited_read`: a coach may read `id, name, email, user_id, invited_by` of coaches whose `invited_by` is one of `my_coach_ids()`. Implemented as a view `invited_coaches` that runs as its owner (`security_invoker = false`, since coaches RLS only shows a coach their own row) and is filtered by `invited_by in (select my_coach_ids())`, so only those columns of invited coaches are visible. Grant select on the view to `authenticated`.
- Existing policies, `link_auth_user`, and `create_coach` stay as they are.

## App

- `src/lib/types.ts`: `InvitedCoach { id, name, email, user_id, invited_by }`; `Data.invitedCoaches`.
- `src/lib/store.tsx`: coach view loads `invited_coaches`.
- `src/coach/Settings.tsx`: new `CoachesPanel` under the Account panel:
  - List of invited coaches: name, email, "Signed up" / "Not signed up yet".
  - "Invite a coach" form: name, email. Calls `rpc('invite_coach')`. On success opens the share sheet.
- `src/coach/Players.tsx`: reuse `InviteSheet` with a new `coachInviteText(name, email, byCoach)`: "{by} added you as a coach on Bandeja. Create your account with this email: {email} at {url}."
- Error copy from the database is shown as-is by `run`.

## Tests — `supabase/tests/coaches_test.sql`

Fictional data on the local Docker Postgres: coach A (coach@x.ch) with player Lena; coach A invites coach B.
1. `invite_coach` creates B with `invited_by = A` and seeded skills/options.
2. Inviting B again fails "already a coach".
3. Inviting Lena's email fails "belongs to a player".
4. Coach B adding a player with Lena's email fails "already has a coach".
5. Coach A adding a player with B's email fails "belongs to a coach".
6. As B: sees no players, slots or groups of A; `invited_coaches` as A lists B, as B lists nothing.

## Not in this version
Removing a coach, moving a player between coaches, a coach who is also a player elsewhere.
