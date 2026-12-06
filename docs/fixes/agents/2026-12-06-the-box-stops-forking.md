# The heart stops forking hundreds of processes a second

**2026-12-06. At the operator's word, after box-watch paged "891 new processes or threads a second" overnight.**

## What was measured

- **The arm's 5-second tick.** `ymir-syn-watch` runs the handoff sweep every 5 s. Each sweep ran the liveness sweep and
  `pr-seal.sh watch`, which calls `gh pr list` on GitHub. That is about 720 GitHub calls an hour, all day. The watcher
  had used 1 h 21 min of CPU in 7 hours, and box-watch named it the top unit (106% of a core).
- **The capabilities register.** `bin/gates/capabilities.sh` asked `grep -qlF name file` for every door against every
  naming file, and for every module against every test file. One run took 264 s and the box made about 592,000
  processes meanwhile. It runs inside every proof of a new `main`, so each merge caused minutes of ~500 forks a second.

## What changed

- `bin/agents/eindri-handoff.sh`: the shelf scan stays on every tick, so a filed report is still a wake within
  seconds. The liveness sweep runs at most every 30 s (`EINDRI_LIVENESS_EVERY`) and the seal watch at most every 60 s
  (`EINDRI_SEAL_EVERY`), by a stamp in the state dir. `0` restores every tick.
- `bin/gates/capabilities.sh`: the naming files and the Python test files are each joined once, each file ended by a
  newline so no match spans two files. Each door or module then costs one `grep`. The run now takes 19 s with about
  46,000 processes on the box, and the register and every fragment are byte-identical to the old run's.

## Tests

- `bin/agents/tests/test_handoff_throttle.sh` (new): three back-to-back sweeps walk the seal watch and the liveness
  sweep once each; interval 0 walks them every sweep.
- `bin/agents/tests/test_handoff_sweep_cost.sh`: still passes.
- Old against new `capabilities.sh` on the same tree: identical register and fragments.
- `bin/gates/tests/test_worker_speaks_to_helm.sh` fails 4 of 6 on unchanged `main` too; this change does not touch it.
