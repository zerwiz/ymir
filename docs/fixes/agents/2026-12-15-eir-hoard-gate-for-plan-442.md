**Component:** agents (`bin/agents/eir-doctor.sh`, `bin/agents/eindri-dispatch.sh`)

**What changed:** the hoard row's gate covers runtime artefacts (including `.status`) and the retired identity-save shelf, and its fix archives both to the state shelf; dispatch keeps its lock on the state shelf and refuses rather than writing one into the record.

**Why:** plan 442 closes P-0152 and P-0197; the gate is what stops the class returning.

**Tests:** `bin/agents/tests/test_hoard_runtime_gate.sh`.

**Source:** plan 442.
