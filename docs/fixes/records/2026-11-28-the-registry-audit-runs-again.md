## records · unversioned · 2026-11-28 — the registry audit runs again

### Why
A batch merge left `bin/records/registry-audit.sh` holding parts of two versions: the old shell report followed the
new embedded Python, so `bash -n` refused the file and the audit never ran. The two argument parsers also ate each
other's flags, so `--list`, `--answer` and `--quiet` were lost.

### What changed
One argument parser for every verb; the unreachable old tail is gone (its container check lives in the Python part).
Found by `bin/gates/script-audit.py`; `tests/test_registry_answers.sh` passes again.

### Files
- `bin/records/registry-audit.sh`

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
