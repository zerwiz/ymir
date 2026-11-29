## vault · unversioned · 2026-11-28 — a Grein can have its own home

### Why
Every session starts from one general home, so a worker for one domain loads the rules and tools of all the others,
and what a domain learns has no place of its own.

### What changed
- `bin/vault/grein-home.py` (new): `list`, `seed` and `check` for the home of one of the eight Greinar (RULES/01).
  The seed is dry unless `--apply` is given, never overwrites, and links `memory`, `state` and `inbox` into
  `$YMIR_HOME/greinar/<grein>/`.
- `bin/gates/checks.d/0556-grein-home.sh` seats the test.

### Proof
- `bin/vault/tests/test_grein_home.py`: 6 tests pass, on temporary folders only.

### Still owed
- No lead is seated, no wake queue exists for a Grein, and no harness has been started in a seeded home.

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
