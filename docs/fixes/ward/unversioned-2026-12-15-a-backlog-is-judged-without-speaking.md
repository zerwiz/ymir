# The judge spoke its whole backlog

**Date:** 2026-12-15 · **Component:** ward (`bin/ward/garmr/brain.py`) · **Errand:** `sindri-garmr-s-judge-floods-the-27329e6c`

## What was wrong

After an update moved the pin, the judge caught up on the findings it had not read and sent each old one through the
notify door, hours after the fact. The operator was alarmed by history.

## What changed

- A live finding older than `alert.speak_within_minutes` (default 15, `0` turns it off) goes to `judged.jsonl`, marked
  `"quiet": "backlog"`, and to the events store. It reaches no door, no speaker and no model.
- A finding whose time cannot be read still speaks. A fixture run (`--file`) is not windowed.
- The door answering `silenced` or `collapsed` is now read as an answer. Before, the judge took it for a missing door.

The price: after an outage longer than the window, a real intrusion from that gap is recorded and not announced. Read
it with `jq 'select(.quiet and .severity=="CRITICAL")' judged.jsonl`.

## The proof

`python3 tests/test_garmr_brain_backlog.py` (gate `garmr-backlog`): 1,000 old HIGH rows speak nothing, one new row
speaks once. 3 passed; `tests/test_garmr_brain_rotation.py` still passes 4.

## Found, not fixed here

The hound's two audit readers drop every line without a `ymir-` key (`bin/ward/garmr/hound.py`, the pre-filters in
`follow_audit` and `read_audit_once`). Audit `PATH` and `EXECVE` lines carry no key, so file findings arrive with an
empty target and exec findings without arguments. A four-line `chmod` record naming `/etc/sudoers` comes out with
`target: ""`. Restoring the paths changes which findings are `CRITICAL`, so it needs its own change and proof.

## CHANGE LOG

- 2026-12-15 — written with the fix.
