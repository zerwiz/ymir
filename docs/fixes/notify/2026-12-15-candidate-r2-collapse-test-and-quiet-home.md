# Round 2 candidate: the collapse test follows plan 430, and house_quiet resolves its home

**2026-12-15 · component: notify, ward · `bin/notify/tests/test_send_collapse.sh`, `bin/ward/house_quiet.py`**

## What was wrong

Merging plan 430 (alarm tiers) with the base batch left two reds in the whole-tree gate that the base did not have.

- `test_send_collapse.sh` still asserted the one-collapse-line-an-hour behaviour that plan 430 retires: the count goes to
  the digest, and a ninth page keeps its own words there. The helm's call: plan 430 wins.
- `house_quiet.py` defaulted the home to a guessed `~/Documents/ymirhome`, which `defaults-guard-seat-paths` refuses.

## What changed

- The test now asserts the new behaviour: no collapse line is made, the arm hears the first eight pages, the rest wait in
  the digest, and the next hour's first page is said. The quiet backlog after a flip stays proven by its own test.
- `house_quiet.py` and `digest.py` resolve the home through `bin/vault/hoard-lib.sh` (the way `alarms.py` does); `$YMIR_HOME` still wins.

## Proof

`bash bin/notify/tests/test_send_collapse.sh` → 5 passed, 0 failed; `house_quiet.py` runs against the real home, exit 0.

## CHANGE LOG

- 2026-12-15 — Hœnir-worker (errand forseti-you-are-the-rules-59-can-bf6658e5), at the helm's word: first entry.
