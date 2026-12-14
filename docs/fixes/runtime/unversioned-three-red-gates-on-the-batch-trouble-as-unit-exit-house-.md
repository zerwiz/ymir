## runtime · unversioned · 2026-12-14 — three red gates on the batch: trouble --as-unit exit, house-engine --help, the homedoor fixed-call bound

### Files
- *(none named)*

## What was wrong and what changed

- `bin/ward/trouble.py` `check`: a union merge kept two `return` lines; the `--report` one shadowed the
  `--as-unit` one, so the timer's pass exited 1 on a red reading. One return now honours both flags.
- `bin/voice/house-engine.py` had no `--help` line; added with `bin/gates/help-line.py --write`.
- `tests/core/test_homedoor.py`: the missing-file restore (P-0154) adds one fixed `ls-files -d` call per
  refresh, so the fixed-cost bound is 45 instead of 40 (still not one call per held file; 300 files, 41 calls).

Proof: `bin/ward/tests/test_trouble.sh` all passed; `pytest tests/core/test_homedoor.py -k held_files_costs`
1 passed; `python3 bin/gates/help-line.py --check` clean.
