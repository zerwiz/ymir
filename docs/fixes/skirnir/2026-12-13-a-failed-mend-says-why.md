# A failed mend of the home map says why, and the retry keeps its trap

## What was wrong

Two faults on the stale-base retry that the nightly home map takes when another machine shipped first.

**1. A failed take said nothing.** When `home-door.sh take` failed, the retry line exited 4 before it printed
`learn-home{ship,status,reason}:"failed",…`, so the scheduler's notice read "rc=4 and no output" — the exact sentence the
2026-11-21 failure row was written to end. The cause was a shape, not a typo: the row was printed by one branch of the
ship, not by the door, so every other way out was silent.

**2. The retry leaked its temp file.** The second pass ran through `exec`, and bash runs no `EXIT` trap when `exec`
replaces the shell, so each mend abandoned the `tmp.*` counter file the trap owns.

## What changed

`systems/skirnir/services/learn-home.sh`

- One helper, `say_failed <why> [<rc>]`, prints the failure row from the shelf and the failing tool's own last words.
  Every non-zero exit after the shelf is known goes through it: hoard unresolved (2), shelf unwritable (3), ship refused
  or take failed (4), the home is not a git tree (5). Each exit code is unchanged, so nothing that reads them moved.
- The take's output is captured instead of thrown at stderr, so the door's own refusal is printed AND becomes the
  reason in the row, which names the path it could not take.
- The second pass runs as a child — `LEARN_HOME_RETRIED=1 bash …; exit $?` — so the status is the same and the trap
  fires once. The trap now removes the ship's log as well as the counters, so a failure mid-mend leaves no file either.

`systems/skirnir/tests/test_learn_home_ship.sh`

- Case (g) runs with a `TMPDIR` of its own and asserts nothing is left in it after a mend.
- New case (h) gives the door a failing `take` and asserts exit 4, the row, the path it could not take, and the door's
  own reason on stderr.

## Proof

`bash systems/skirnir/tests/test_learn_home_ship.sh` — 30 passed, 0 failed.

`bash bin/gates/guards.sh --base origin/main` — every ward PASS; `lessons-guard` clean over the 6 changed files;
`fixes-guard --check` ok.
