**Standing:** main has tournaments (0017–0018), player places (0019), club self-registration (0020), level-test quality + balls setting (0021–0022), tab bar fix (PR #13 merged, confirmed on the phone). Welcome slides PR #1 awaiting review.
**Done recently:**
- Tab bar: fixed again with every page taller than the screen (iOS lays non-scrolling pages out short).
- Level test: one quality tap per block (weak/ok/good), suggested score, balls per block in Settings.
- Clubs register themselves; main admin invites a desk per place; place switcher.
**Next:**
- User feedback from real use; deferred minors from the tournament reviews; welcome slides PR #1.
**Blocked / needs the user:** `supabase db push --linked --yes -p …` for 0018–0022 if not done yet; set the provider's country/city on the desk Places page.
