# Gates: scripts stop loudly, failures are named, and a test must be able to fail

**Plan 389, phases 2 to 5. Built 2026-12-03.**

## Why

Under `set -e`, an unguarded failure ended a script with no message, no state and no notice. The next tick ran the same
doomed step again. A worker's failure arrived as one sentence, so the helm could not tell a spent budget from a crash.
No run proved that a test written for a bug would catch that bug again.

## What changed

| Phase | File | Change |
|---|---|---|
| 2 | `bin/gates/loud-stop.sh` | New helper. Source it after `set -e`: an ERR trap names the line, the command and the exit code, and sends one notice. Control flow is unchanged. |
| 2 | 42 scripts under `systems/snotra/services/`, `bin/seat/clocks.sh` | Source the helper. None of them is sourced by another script. |
| 2 | `bin/gates/script-audit.py` | Sourcing `loud-stop.sh` counts as the ERR trap. |
| 3 | `src/ymir_runtime/watch.py` | `failure_kind()`: budget, denied tool, crash, refusal or unknown, from the status line and the report. A `failed:` wake and a dead-worker wake carry `[why: …]`. |
| 4 | `bin/gates/mutation-run.sh` | New. It undoes each fix's code in a throwaway worktree and runs the fix's tests. A test that stays green is named. |
| 5 | `bin/gates/guards/script-hardening-guard.sh`, `config/hardened-folders` | New ward, added to the one list in `bin/gates/guards.sh`. |

## Tests

- `bin/gates/tests/test_script_audit.sh`: the helper counts as a trap; a planted failure stops at the same line and
  names it; every hardened folder is clean.
- `src/ymir_runtime/tests/test_watch.py`: the four kinds and `unknown`; a `failed:` wake ends with its kind. Two pinned
  dead-worker lines now end with `[why: unknown]`.
