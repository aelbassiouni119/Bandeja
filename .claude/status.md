**Standing:** Production DB in sync with the repo (migrations 0001–0013 applied 28 Oct 2026); desk admin added. Welcome slides on PR #1 (branch `welcome-slides`), awaiting Amin's review.
**Done recently:**
- 0012: no overlapping sessions per coach, every session on a court, slot deletion notifies players, desk moves check the coach; desk sees each coach's planned sessions.
- 0013: fixed player sign-up (0005 had blocked the account-linking trigger); Book.tsx honours the off-day cutoff.
- Three-side flow tests (DB + UI) run on local copies only; fake data removed.
**Next:**
- Welcome slides PR: levels-slide decision, phone check, merge.
- Optional UX items from the UI test: stepper double-tap, partner row wording, 2-min poll latency, WhatsApp button when nothing offered, preselected taken court, clipped 06:00 label.
- Hassan's old 90-min slots SQL (if still wanted); separate login per role (later).
**Blocked / needs the user:** nothing
