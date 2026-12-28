# time · 2026-12-28 — Sága's short head fits its budget with margin

## What went wrong

Eir's lore audit measured the Sága session-start head over its budget: `bin/time/saga-session-start.sh --check`
printed 61–63 lines and 8260–8471 bytes against the 60-line / 8192-byte cap. The variable blocks in the head were
allowed too much room when the house was busy.

## What changed

| file | change |
|---|---|
| `bin/time/saga-session-start.sh` | the needs block asks `decision.sh head` for 3 rows (was 5; the `… N more: bin/agents/decision.sh list --fleet` pointer still names the rest); the live errand block caps live rows at 4 (was 6); the well brief is cut to 2 lines (was 3). Every section door is unchanged. |
| `bin/time/tests/test_saga_head.sh` | a busy-state test fills the state with 10 live errands, 8 open decisions, 3 questions and 5 wakes, and asserts `--check` still passes; three more assertions pin the caps in the script. |
| `.agents/skills/galdr-ymirsystem/assets/brokk-distro-runtime.md` | the Sága reference now names the 2-line well cap and the 3-decision cap (the digest still carries the top five). |

Measured after the change: 56 lines / 7657 bytes (`bin/time/saga-session-start.sh --check`).

## Proof

```
bin/time/saga-session-start.sh --check
bash bin/time/tests/test_saga_head.sh
```

The head test passes 47/47 (run with `BROKK_ROOT_OVERRIDE` unset so the hook test resolves the fake project home).
