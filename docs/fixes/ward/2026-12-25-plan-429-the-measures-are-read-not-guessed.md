# The measures of plan 429 are read from the ledgers

**Component:** ward · **Date:** 2026-12-25 · **Plan:** 429

**Symptom.** Plan 429 names a measurement for each saving, but nothing read them; the wake rate and judge count were
quoted from memory of one evening.

**Fix.** `bin/ward/cheap-measures.py [--days N] [--json]` counts, from this machine's state: wake-queue lines per
hour and class (a routine alert in class `voice` is a fault, P-0176), judge runs per day (`.reviewed/*.judged`), and
local-model steps against cloud fallbacks with their tokens. Cloud spend by model is not on this machine's state, so
the report says "not read here" and does not print a number it lacks.

**Tests.** `bin/ward/tests/test_cheap_measures.py`, gated as `cheap-measures` (`9392`).
