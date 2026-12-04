# A stale judge claim is adopted only on a second death signal

**Date:** 2026-12-04 · **Component:** agents (the review spine's claim block)

## What was wrong

The spine adopted any judge claim `claim.sh` offered as STALE. But nothing in the house beats a judge claim (no
caller of `claim.sh heartbeat`; every judge claim on the shelf carries `heartbeat == started`), so a claim older than
`CLAIM_STALE_SECONDS` belonged to a live judge as often as a dead one. The door could seat a second judge on one head,
most sharply beside a judge that filed `needs-decision` and waits. The test's LIVE case only proved a claim taken
seconds ago, not the case the safety rests on.

## The change

`bin/agents/eindri-review-spawn.sh` gains `stale_holder_dead`, called before the adopt. A stale offer always names
another seat (`claim.sh` refreshes this seat's own stale claim itself), and it is adopted only when this machine can
see the holder dead:

- the holder errand's record here (`state/<errand>.status`) is terminal: `done`, `failed`, `accepted`, `returned`,
  `closed` → adopted;
- the record is unfinished and no herdr seat stands in its `.yggdrasil/<errand>` tree (read through
  `bin/seat/herdr-agents.py`, cwd or foreground cwd) → adopted;
- `needs-decision`, a standing seat (working or idle), no record on this machine, or herdr that cannot be asked →
  refused exactly as before, with the reason on stderr.

A holder on another machine leaves no record here, so its stale claim stays refused; adopting it is a deliberate
`claim.sh take … --adopt-stale`, never this door's guess.

## Proof

`bin/agents/tests/test_review_stale_claim.sh` runs the spine's real claim block against the real `claim.sh`, herdr
stubbed: a claim stale by the clock whose record reads `working` and whose seat stands is **not** adopted, and the
ledger still names the living holder; likewise an idle standing seat, `needs-decision`, no record here and no herdr.
A terminal record, and an unfinished record with no seat, are adopted. 26 passed, 0 failed. Mutation: the second
signal removed (`&& stale_holder_dead "$_co"` dropped) → 16 passed / 10 failed.
