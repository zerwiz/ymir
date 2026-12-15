## voice · unversioned · 2026-12-15 — control_markup answers --help

### Why
The folded plan-451 phone branch added `bin/voice/control_markup.py` with no help line, so `bin-help` was red.

### What changed
`bin/voice/control_markup.py` stamped with `bin/gates/help-line.py --write`.

### Proving it
`python3 bin/gates/help-line.py --check` — clean.

## CHANGE LOG

- 2026-12-15 — fix-candidate-2026-12-15: the new script answers --help.
