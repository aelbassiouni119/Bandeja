# Bandeja status
- **Standing:** Welcome slides built on branch `welcome-slides` (PR open); desk/courts work on main still waits for migrations 0008–0011.
- **Done recently:**
  - Welcome slides: 8 scenes ported from the prototype with Step 1 fixes (real labels, no court on offered rows, 3-seat group, level stepper, fixed five courts + clash refusal), first-launch gate, Replay intro in Settings, `?as=` hint on sign-in, install slide skipped when standalone, reduced motion, a11y.
  - Review material in `docs/welcome-slides/` (side-by-side recording, rest/strip comparisons, reduced-motion frames).
- **Next:** Amin approves the slide 6 wording and the coach/desk hints; check the intro on a real iPhone (recording was Chromium emulation; simulator rendered fine but couldn't be driven); merge.
- **Blocked / needs the user:** `supabase db push --linked --yes` (0008–0011) + `select public.add_venue_admin('elbassiouniamin2@gmail.com');`; Hassan's old 90-min slots SQL.
