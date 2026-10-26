**Standing:** Live at https://bandeja-nine.vercel.app. Booking is request-then-confirm (migration 0003 applied). Admin role for Amin (0002).

**Done recently:**
- 0003_requests.sql: players request offered slots or off-day times, coach confirms one per slot, losers notified; open group sessions (join / coach assigns, 3 players max); in-app notifications; everyone can invite anyone who allows invites.
- Reviewed by a fresh agent; deadlock and cancel-overwrite races fixed; leave_request added. Tests: supabase/tests/*.sql on postgres:16 Docker.

**Next:**
- Smoke test on the phone with the Coach/Player switch: offer a slot, request it, confirm, see the Updates panel.
- Notification delivery (email/push) is future work, noted in README.

**Blocked / needs the user:**
- Hassan still has to sign up with hassouniko259@yahoo.com.
