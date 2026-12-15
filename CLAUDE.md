# Bandeja: notes for Claude Code

Padel coaching web app: React + Vite + TypeScript, Supabase (Postgres, Auth, Storage), deployed on Vercel as an installable web app. Read README.md for setup and structure.

## Database rules (the project has "Automatically expose new tables" OFF and automatic RLS ON)
- For a new table, enable RLS, write policies, and `grant select, insert, update, delete on public.<table> to authenticated;`. Without the grant the app gets "permission denied"; without policies it silently gets no rows.
- For a new function the app calls, add `grant execute ... to authenticated;` Never grant anything to `anon`.
- Rules players must not bypass (limits, party size, who can see whom) live in SECURITY DEFINER functions with explicit caller checks.
- Put schema changes in new numbered files in `supabase/migrations/` and test them with `supabase/tests/` on a local Postgres before running them in Supabase.

## Conventions
- Every row has `coach_id` (multi-trainer ready). Dates are plain `YYYY-MM-DD` in the coach's time zone (`coaches.timezone`).
- Players see other players only through the `player_cards` view (name + photo).
- UI copy: plain, short sentences; tap-to-pick over typing for the coach.
- Check with `npm run build` (type-check + build) before pushing.
