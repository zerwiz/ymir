**Component:** home (`bin/vault/home-writers.yaml`)

**What changed:** the home write guard's refusal for a retired `hodd/saves/assistant/**` path pointed at `bin/vault/retire-runtime.sh`, a script that does not exist. It now names the real mend, `bin/agents/eir-doctor.sh fix hoard`, which archives the shelf to `state/retired` and removes it from the tree.

**Why:** a refusal must tell the writer what to do next (plan 442, P-0197). Found while checking plan 442 against main: every other part of the plan was already built (PR #1292) and its tests pass.

**Tests:** `bash bin/vault/tests/test_home_write_guard.sh` (all ok).

**Source:** plan 442 verification errand plan442-home-one-writer.
