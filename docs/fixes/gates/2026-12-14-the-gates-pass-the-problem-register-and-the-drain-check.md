## gates · unversioned · 2026-12-14 — the gates pass the problem register and the drain check (plans 424, 425)

### Why

The pull request that built the problem register's door and the wake drain's guard (plans 424 and 425) turned the
`whole-tree` gate red on three rows:

- `mocks-vocabulary` and `compliance`: the mocks scan reported `bin/records/problem_register.py:39`, the `EMPTY = {…}`
  set. That set lists the words that count as **no owner** (`todo`, `tbd`, `unknown`, …), so the door can refuse a
  row that names one. The word `todo` there is the data the door refuses, not a half-built door.
- `defaults-guard-seat-paths`: `bin/gates/checks/wake-drain-check.sh` named its throwaway home `$T/home`, so its
  paths read `…/home/hodd/memory/…`. The defaults guard matches that shape as a guessed `/home/<user>/` path.

### What changed

- `.agents/skills/galdr-ymirsystem/scripts/mocks-scan.sh` excuses the one assignment
  `bin/records/problem_register.py:<n>:EMPTY = {`, and documents why with the other declared vocabulary. Any other
  line of that file is still scanned.
- `.agents/tests/mocks-scan.test.sh` proves both sides: the `EMPTY` line passes, and a stub in the same file is
  still caught.
- `bin/gates/checks/wake-drain-check.sh` keeps its throwaway home in `$H` (`$T/fixture-home`). The check still sets
  it as `YMIR_HOME`, so the drain resolves the home through the resolver as before.

### Proof

- `bash .agents/tests/mocks-scan.test.sh`: every case ok, including "the shipped tree passes its own scan".
- `bash .agents/skills/galdr-ymirsystem/scripts/compliance-check.sh`: exit 0.
- `bash .agents/tests/defaults-guard-seat-paths.test.sh`: exit 0.
- `bash bin/gates/checks/wake-drain-check.sh`: `wake-drain-check: PASS`.
