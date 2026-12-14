## agents · unversioned · 2026-12-14 — the Veil's help keeps both texts after the catch-up

### Why
The judge's item on #1188 (`338d06aaa`): the PR conflicted with main in the `sweep` help of `bin/agents/veil.sh`.
Main's #1180 added the `VEIL_STALE_S` paragraph there, and this PR rewrote the same lines for UNDELIVERABLE items.

### Files
- `bin/agents/veil.sh` (help header, the `--help` range, the `Env:` line)

### What
`origin/main` is merged in and both paragraphs are kept: the UNDELIVERABLE ending, then the 48 h staleness rule. The
`--help` range is widened to `2,67p` so the `Exit:` line still prints, and `VEIL_STALE_S (172800)` is named on the
`Env:` line beside `VEIL_GIVE_UP_S`.

### Verified
`bin/agents/tests/test_veil.sh` 33 passed, 0 failed · `bin/agents/tests/test_veil_reaches_the_arm.sh` 27 passed,
0 failed · `.agents/tests/saga-wake-drain-classes.test.sh` 34 passed, 0 failed. `veil.sh --help` ends on the `Exit:` line.
