# Bandeja status
- **Standing:** Desk (venue admin) side built in three parts, all committed, under review; migrations 0008–0010 not yet applied (user runs `supabase db push --linked --yes`), then push main.
- **Done recently:**
  - 0008 desk role + Desk view (Coaches, Customers, Tournaments placeholder); 0009 courts on sessions, rentals, per-court clash rule, desk court calendar; 0010 session moves with coach acceptance.
  - Tests: desk_test, courts_test, moves_test pass; older suites unchanged.
- **Next:** reviewer findings → fix pass; apply migrations; add the user's email with `select public.add_venue_admin('elbassiouniamin2@gmail.com');`; test on phone.
- **Blocked / needs the user:** db push; Hassan's old 90-min slots (SQL in earlier message). Handoff: player transfer between coaches (history/open bookings policy undecided), request-to-become-admin flow, tournaments.
