## gate · 2026-12-15 — Níðhöggr submits and reads back its rung-1 steer

### Why

Níðhöggr's rung 1 typed its steer into a Claude worker's prompt box but never pressed Enter, so the worker sat idle
with the steer unsent (P-0160). The break door now reads the box back, presses Enter once when text still stands
there, and only calls the steer `steered` when the box reads empty (or a dim suggestion); otherwise it exits 1 with
`not delivered`, and the Nornir job files that wording.

Two gate files wire the plan-438 lifecycle test and the Níðhöggr test into CI.

### Files

- `bin/gates/nidhogg.sh`
- `bin/time/nornir-job-nidhogg.sh`
- `bin/gates/tests/test_nidhogg_break.sh`
- `bin/gates/checks.d/9368-errand-lifecycle.sh`
- `bin/gates/checks.d/9373-nidhogg-break.sh`

### Test

`bash bin/gates/tests/test_nidhogg_break.sh` and `bash bin/agents/tests/test_errand_lifecycle.sh`.
