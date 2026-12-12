## agents · unversioned · 2026-12-12 — the index rows this change owns are re-derived at its head

### Why

The judge's fourth round found that the body said `bin/forge/INDEX.md` was re-derived at the head while two
of its rows were not: `check-rollup.py` still read 121 lines (148 at the head) and `test_check_rollup.sh` 74
(86). It is the same class as round three, where the `pr-seal.sh` row in `bin/agents/INDEX.md` was stale
(12 callers and 606 lines, 14 and 618 at the head). A register row a change owns is part of the change.

The identity ward also refused the body on its own: a zero timestamp written in full, with its clock part,
reads to the address ward as an IPv6 address. The body now names that stamp as the zero year `0001` instead.

### What changed

- `bin/forge/INDEX.md`: the `check-rollup.py` and `test_check_rollup.sh` rows, from `bash bin/gates/inventory.sh`
  at this head.
- `bin/agents/INDEX.md`: the `pr-seal.sh` row only, from the same run. Every other row the generator moved
  belongs to other changes and is left as it was.
- The pull-request body: the zero stamp is written without its clock part.

### Test

`bash bin/gates/inventory.sh` at this head moves no row of `bin/forge/INDEX.md` and no `pr-seal.sh` row;
`bash bin/forge/tests/test_check_rollup.sh` — `check-rollup.test: all ok`.

### Files

- `bin/forge/INDEX.md`
- `bin/agents/INDEX.md`
