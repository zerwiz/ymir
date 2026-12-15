**Component:** hoard (`bin/agents/eir-doctor.sh` hoard row, `bin/agents/eindri-dispatch.sh`)

**What changed:** Eir's `hoard` row now refuses `.status` files as well as `.lock`/`.pid`/`.sock`/`.lease`/`.woke` runtime artefacts in `hodd/`, and refuses the retired identity-save shelf `hodd/saves/assistant/`. Its mend (`f_hoard`) moves runtime artefacts to `$YMIR_HOME/state/retired-runtime/` and archives `hodd/saves/assistant/` to `$YMIR_HOME/state/retired/saves-<time>/`, committing the retirement on a home repo. `eindri-dispatch.sh` no longer falls back to a lock in the record when the state folder cannot be made: it stops loudly.

**Why:** plan 442 item 3 keeps runtime out of the record and closes P-0152 and P-0197.

**Tests:** `bin/agents/tests/test_hoard_runtime_gate.sh`.

**Source:** plan 442; P-0152, P-0197.
