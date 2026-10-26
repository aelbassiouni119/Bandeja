# Bandeja status
- **Standing:** Request-based booking live; first round of Hassan's test feedback fixed (slot length picker, 30 s auto-refresh, badge for every request, party-based group picker, plain people list for the coach).
- **Done recently:**
  - Coach picks 60/90/120 min when adding a slot (default from Settings).
  - App reloads every 30 s while open; coach badge counts all open upcoming requests.
  - Group request: pick people, optional "Anyone can join"; coach sees "Amin (made it) · Lena (invited) · Marco (confirmed)".
- **Next:** Hassan re-tests; notification delivery (email/push) still open.
- **Blocked / needs the user:** run in the Supabase SQL editor to fix his existing slots: `update coaches set slot_len = 60; update slots set duration = 60 where status in ('draft','open') and day >= current_date;`
