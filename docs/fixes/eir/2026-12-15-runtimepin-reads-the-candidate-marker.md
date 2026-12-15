## eir · unversioned · 2026-12-15 — Eir takes a pin on the marked candidate as healthy

`runtimepin` read a pin on the candidate as "commits on the pin are not on origin/main" and `armpin` as behind, and
their mends moved the machine back. Both now resolve the branch through the candidate marker, and the `runtimepin`
row says which candidate it stands on. A pin on neither branch is still red.

Test: `bin/engine/tests/test_runtime_candidate.sh`.
