**Standing:** Player-side places on branch `player-places` (PR #5); production has 0001–0017 applied, 0018 merged (push pending), 0019 in the PR. Welcome slides PR #1 awaiting review.
**Done recently:**
- 0019 + UI: players tied to one provider, place and court picked in the request form, coach accepts on the requested court.
- 0018 + UI: players report/confirm/dispute scores, desk sets score/walkover/void, close tournament applies doubles Elo and writes rating events, results tables, country rankings, rating curve.
- Tournaments part 1 merged and migrated (3 Nov).
**Next:**
- Review fixes on part 2, merge, `supabase db push` for 0018.
- Player-side place logic; welcome slides PR #1; deferred minors from the tournament reviews.
**Blocked / needs the user:** review/merge PR #5, then `supabase db push --linked --yes -p …` (applies 0018 and 0019); set the provider's country/city on the desk Places page.
