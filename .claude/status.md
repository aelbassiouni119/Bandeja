**Standing:** Club self-registration on branch `provider-signup` (PR to review); app-shell tab bar fix on PR #8. Production: 0001–0017 applied, 0018–0019 merged (user pushes), 0020 in the PR. Welcome slides PR #1 awaiting review.
**Done recently:**
- 0020 + UI: clubs register themselves (main admin), place address, desk invitations per place, main admin's place switcher.
- 0019 + UI: players tied to one provider, place and court picked in the request form, coach accepts on the requested court.
- 0018 + UI: players report/confirm/dispute scores, desk sets score/walkover/void, close tournament applies doubles Elo and writes rating events, results tables, country rankings, rating curve.
- Tournaments part 1 merged and migrated (3 Nov).
**Next:**
- Review fixes on part 2, merge, `supabase db push` for 0018.
- Player-side place logic; welcome slides PR #1; deferred minors from the tournament reviews.
**Blocked / needs the user:** merge PR #8 (tab bar) and the provider-signup PR, then `supabase db push --linked --yes -p …` (0018–0020); check the tab bar on the phone.
