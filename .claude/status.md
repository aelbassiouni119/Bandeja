**Standing:** Tournaments part 1 on branch `tournaments` (PR pending review); production has 0001–0016. Welcome slides PR #1 awaiting review.
**Done recently:**
- 0017 + UI: competitor profiles (ID, seeded rating), provider country, desk creates/publishes tournaments with divisions, pair registration with partner accept, generated round-robin schedule blocking courts.
- Providers and places merged and deployed (3 Nov).
**Next:**
- Tournaments part 2: score entry with opponent confirmation, walkover/void, close tournament and update points, rankings, profile curve.
- Player-side place logic; welcome slides PR #1.
**Blocked / needs the user:** review/merge of the tournaments PR, then `supabase db push --linked --yes -p …` for 0017.
