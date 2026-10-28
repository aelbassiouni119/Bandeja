**Standing:** DB logic covered end to end by `supabase/tests/flows_test.sql` (coach / player / desk flows on a local throwaway Postgres); all expectations pass.
**Done recently:**
- Added `supabase/tests/flows_test.sql` (run: `supabase/tests/fresh.sh flows_test.sql`).
- Found: a coach can be double-booked (overlapping, non-identical start times) via off-calendar requests or direct inserts; deleting an offered slot silently drops its requests; `propose_move` does not check the coach's own overlap.
**Next:**
- Decide whether to add a same-coach overlap check (trigger on slots + in request_session) and a notification when an offered slot with requests is deleted.
**Blocked / needs the user:** nothing
