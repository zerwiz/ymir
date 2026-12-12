## agents · unversioned · 2026-12-12 — the selftest counts what it proves, and the record says only what the head carries

### Why

The judge's third round named two faults, both in the record rather than the rule.

1. The selftest printed a fixed `8 ok` while proving nine assertions — a count written by hand drifts
   the moment a check is added. It now counts the checks it ran and prints that number.
2. The pull-request body and one note had grown claims the head does not carry: `ship.sh` and
   `ship-watch.sh` named as if this branch changed them, nine checks where the test has seven, and a
   note that said the body had been corrected when it had not. A record that overstates a change is a
   fault in the record, not a detail — and a note cannot vouch for a correction that arrives after it.

### What changed

- `bin/forge/check-rollup.py --selftest`: each proof is one `check(...)`; the closing line prints
  `check-rollup --selftest: %d ok` from the count (`9 ok` today), never a literal.
- `docs/fixes/agents/unversioned-2026-12-12-the-seal-waits-for-a-check-that-has-not-run.md`: says what
  happened — the body is corrected in the same round the note arrives in, and the note cannot precede it.
- The pull-request body is rewritten to the head: no reader but the seal's two roads, seven test checks,
  the selftest's counted assertions, and an explicit line that `ship.sh` and `ship-watch.sh` are NOT
  changed here (they still walk every row, which is a follow-up of its own).

### Test

`bash bin/forge/tests/test_check_rollup.sh` — `check-rollup.test: all ok`, seven checks, the first of
which is the selftest printing its own count.

### Files

- `bin/forge/check-rollup.py`
- `docs/fixes/agents/unversioned-2026-12-12-the-seal-waits-for-a-check-that-has-not-run.md`
