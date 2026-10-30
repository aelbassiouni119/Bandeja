**Standing:** Providers and places built on branch `providers` (PR open); production has migrations 0001–0014, 0015 (test drafts) and 0016 (providers) are in the repo and not yet pushed. Welcome slides on PR #1, awaiting review.
**Done recently:**
- 0016 + UI: a provider owns places (courts, opening hours, own calendar); desk adds/removes coaches, Places page; coaches pick provider and place; coach referrals removed. `providers_test.sql` + all suites green.
- 0015: unfinished level tests are kept and resumable (banner on Players/Groups).
- Six UX items from the UI test fixed; 0014 live updates for players.
**Next:**
- Amin reviews the providers PR, merges, runs `supabase db push --linked --yes -p …` (0015, 0016), renames the "Bandeja" provider/place on the desk Places page.
- Player-side place logic (which places a player books at) — to discuss.
- Welcome slides PR #1: levels-slide decision, phone check, merge.
**Blocked / needs the user:** PR review and the db push.
