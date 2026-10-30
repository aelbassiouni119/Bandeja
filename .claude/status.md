**Standing:** Production DB has 0001–0013 (28 Oct 2026); 0014 (live updates for players) is in the repo and not yet pushed. Welcome slides on PR #1 (branch `welcome-slides`), awaiting Amin's review.
**Done recently:**
- 0012: no overlapping sessions per coach, every session on a court, slot deletion notifies players, desk moves check the coach; desk sees each coach's planned sessions.
- 0013: fixed player sign-up (0005 had blocked the account-linking trigger); Book.tsx honours the off-day cutoff.
- Unfinished level tests are kept and resumable (0015 test_drafts, banner on Players/Groups).
- Six UX items from the UI test fixed: stepper fast taps, partner row wording, live updates for players (0014), WhatsApp button hidden when nothing is left, Add slot picks a free court, 06:00 label.
**Next:**
- Welcome slides PR: levels-slide decision, phone check, merge.
- Hassan's old 90-min slots SQL (if still wanted); separate login per role (later).
**Blocked / needs the user:** run `supabase db push --linked --yes -p …` for 0014 and 0015.
