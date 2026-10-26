**Standing:** Live at https://bandeja-nine.vercel.app, auto-deploys from GitHub main. Admin role added (migration 0002).

**Done recently:**
- 0002_admins.sql: coach_admins table, helpers include admins, Coach/Player switch in the top bar. Tested on local Postgres, pushed to Supabase.
- Amin's Gmail registered as admin + player under Hassan (links on email confirmation).
- Supabase diagnosis: SMTP sender must be the Gmail account; Site URL was still localhost.

**Next:**
- Amin confirms the Supabase fixes, signs up with Gmail, tests both views.
- Hassan signs up with his Yahoo email.

**Blocked / needs the user:**
- Supabase dashboard: SMTP sender email → elbassiouniamin2@gmail.com; Site URL → https://bandeja-nine.vercel.app.
