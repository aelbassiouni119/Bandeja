# Bandeja status
- **Standing:** Coach referrals built and reviewed (commits up to "Review fixes" on local main). Not yet deployed: migration 0004 must be applied before the code is pushed, or coach logins break on the missing view.
- **Done recently:**
  - 0004_coach_referrals.sql: invite_coach, one role per email (players trigger), coach row guard, invited_coaches view; coaches_test.sql passes, older tests unchanged.
  - Settings → Coaches panel with invite form and share message.
- **Next:** user runs `supabase db push --linked --yes`, then `git push origin main` (Vercel deploys).
- **Blocked / needs the user:** the db push (permission classifier blocked it). Also Hassan's old slots still 90 min (SQL in earlier message).
