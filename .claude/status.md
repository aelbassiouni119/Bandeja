# Bandeja status
- **Standing:** Desk side built, reviewed and fixed; code pushed. Migrations 0008–0011 still need `supabase db push --linked --yes` by the user, then `select public.add_venue_admin('elbassiouniamin2@gmail.com');` in the SQL editor.
- **Done recently:**
  - 0011 court availability: Courts timetable button for coaches (Calendar) and players (Book); Add slot and Request another time only offer free times.
  - 0008 desk role + Desk view (Coaches, Customers, Tournaments placeholder); 0009 courts on sessions, rentals, per-court clash rule, desk court calendar; 0010 session moves with coach acceptance.
  - Tests: desk_test, courts_test, moves_test pass; older suites unchanged.
- **Next:** reviewer findings → fix pass; apply migrations; add the user's email with `select public.add_venue_admin('elbassiouniamin2@gmail.com');`; test on phone.
- **Blocked / needs the user:** db push; Hassan's old 90-min slots (SQL in earlier message). Handoff: request-to-become-admin flow, tournaments. The desk never moves players between coaches (decided).
