# A late brief watch does not call a brief that ran "missing"

**Date:** 2026-12-06 · **Component:** time · **Found by:** the heart's alert at 15:44 on 2026-12-05

## What broke

`bin/time/nornir-job-brief-watch.sh` judges "this morning" as "a run stamp at most 90 minutes old". On
2026-12-05 the heart's Nornir clock had retired (no live session lock), and the 07:05 watch caught up at
15:44. The brief had run at 07:00 (stamp `05:00:41Z`), but 523 minutes is past the window, so the watch
raised "the 07:00 brief did not run this morning".

## The fix

The run's own day, in the machine's zone (the zone the row fires in), is carried as `RUN_DAY`. A run on
the day being judged is this morning's however late the watch looks; a run from another day still has to
be inside the window. Test: `LateWatch` in `bin/time/tests/test_brief_watch.sh` (fails on the old watch,
passes now; 27 of 27 pass).
