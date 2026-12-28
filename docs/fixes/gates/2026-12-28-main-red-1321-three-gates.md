## gates · unversioned · 2026-12-28 — main red #1321: the card's test path and two missing --help lines

Three gates were red on main `71fe7b3e`: capability + capability-cards, and bin-help.

### What changed

- `bin/model/cheap-step.py`: the card's `test:` line names `bin/model/tests/test_cheap_step.py`, the file that exists (it said `.sh`).
- `bin/forge/candidate-table.py` and `bin/ward/cheap-measures.py`: stamped their `--help` answer with `bin/gates/help-line.py --write <path>`; both now answer `--help` before anything else runs.

Test: `bash bin/gates/capabilities.sh --check`; `python3 bin/gates/help-line.py --check`; `bash bin/gates/tests/test_capability_cards.sh`.
