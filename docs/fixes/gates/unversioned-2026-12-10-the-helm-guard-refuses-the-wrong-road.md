## gates · unversioned · 2026-12-10 — the helm guard refuses the wrong road

The helm did mechanical work by hand and took roads that skip the engine: pushes and merges, raw agent seats,
hand-made worktrees and plan numbers, hand unit edits. A rule in a document did not stop it (plan 343).

### What changed

- `bin/gates/checks/helm-guard.rules.json` (new) — one table: each refused road and the door it names.
- `bin/gates/checks/helm_guard.py` (new) — reads the table, finds out whether the session is the helm (the arm
  lease names its harness process), refuses or allows. `YMIR_GUARD_OVERRIDE=<reason>` passes one command, loudly,
  and writes the reason to Runes.
- `.pi/extensions/helm-guard.ts` (new) — pi's `tool_call` for bash, write and edit.
- `bin/seat/harness-extensions-install.sh` — seats one Claude Code `PreToolUse` hook that runs the guard from the
  pin.

### Proof

`python3 tests/test_helm_guard.py` — every rule fires on its bad command and stays quiet on its door, in both the
Claude Code hook and the pi extension. Run before the guard existed, the tests failed.

## CHANGE LOG

- 2026-12-10 — written with plan 343.
