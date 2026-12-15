# The collapse line was said once per event

**Date:** 2026-12-15 · **Component:** notify (`bin/notify/send.sh`) · **Errand:** `sindri-garmr-s-judge-floods-the-27329e6c`

## What was wrong

Past eight lines an hour from one source, the door printed "more than 8 … events this hour". It printed it for
**every** later event, because the line was deduped by the event's own group and each finding has its own. A
judge catching up on its backlog woke the arm about 60 times in five minutes.

## What changed

- The collapse line has a group of its own, one per machine and source. It is said once an hour.
- A later event of that hour is `collapsed`: written to Runes and counted, said nowhere.
- The next line from that source carries the count. A later collapse line says `repeated N×`; an ordinary line says
  `N× more … events were collapsed`.
- `--silence` on the collapse line's group silences it. `CRITICAL` lines and records are still never collapsed.

## The proof

`bash bin/notify/tests/test_send_collapse.sh` (gate `notify-collapse`): 50 events make 8 lines and exactly one
collapse line, 41 are recorded as collapsed, and the next hour's line carries 41. 8 passed.

## CHANGE LOG

- 2026-12-15 — written with the fix.
