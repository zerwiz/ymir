#!/usr/bin/env bash
# guards-judge-their-repo — every ward in bin/gates/guards/ judges the repository it is run in, not the one it lives in (2026-12-11).
gate guards-judge-their-repo "every ward judges the repository it is run in: a planted finding is refused, a clean one passes" python3 "$ROOT/bin/gates/tests/test_guards_judge_their_repo.py"
