## eir · unversioned · 2026-12-14 — Eir sees a source clone with no git hooks

A seat's source clone had no `core.hooksPath`, so no commit or push there met a gate. Eir runs from the pin and judged
only the pin's hooks, so the row stayed green.

### What changed

- `bin/agents/eir-doctor.sh`: the `gates` row also reads the source clone (`$YMIR_REPO`, else `~/ymir`); its mend
  sets `core.hooksPath .githooks` there when none is set. A path chosen on purpose is left alone.

Test: `bin/agents/tests/test_eir_source_hooks.sh`.
