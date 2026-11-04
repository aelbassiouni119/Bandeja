**Standing:** Tournaments part 2 on branch `tournaments-2` (PR to open/review); production has 0001–0017 and the part-1 UI (PR #3 merged 3 Nov). Welcome slides PR #1 awaiting review.
**Done recently:**
- 0018 + UI: players report/confirm/dispute scores, desk sets score/walkover/void, close tournament applies doubles Elo and writes rating events, results tables, country rankings, rating curve.
- Tournaments part 1 merged and migrated (3 Nov).
**Next:**
- Review fixes on part 2, merge, `supabase db push` for 0018.
- Player-side place logic; welcome slides PR #1; deferred minors from the tournament reviews.
**Blocked / needs the user:** review/merge of the part-2 PR, then `supabase db push --linked --yes -p …` for 0018; set the provider's country/city on the desk Places page.
