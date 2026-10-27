# Bandeja status
- **Standing:** Shared-court logic built and tested (migration 0007), dormant: no coach has a court_id and the app has no screen for it. Needs `supabase db push --linked --yes` by the user.
- **Done recently:**
  - 0007: courts table, coaches.court_id, court_clash(), triggers on slots and booking_requests; courts_test.sql passes, other suites unaffected.
  - Realtime live updates (0006) and own names/photos (0005) are live.
- **Next:** user applies 0007; if the coaches want shared courts, add a Settings control and "taken by X" hints in the calendar.
- **Blocked / needs the user:** db push for 0007; Hassan's old 90-min slots (SQL in earlier message).
