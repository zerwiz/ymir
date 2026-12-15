**Component:** gates (`bin/gates/checks.d/`)

**What changed:** the new plan 442 proofs are wired into the gate suite: `0571-home-write-guard`, `0572-registry-writers`, `0573-home-clock-hold`, `0574-hoard-runtime-gate`, `0575-todo-ships`; `0552-backup-honest` now states the state-shelf contract.

**Why:** a guard whose test runs nowhere is a decoration; plan 442's guards must go red in CI when they return.

**Tests:** the five gate files above.

**Source:** plan 442, RULES/59.
