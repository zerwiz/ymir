# The liveness archive refuses a flag with no value; unproven seats stay judged

**Date:** 2026-12-06 · **Component:** agents

## What was wrong

Two faults in the narrowed liveness sweep, found in review:

- `eindri-liveness.sh archive --days` or `archive --restore` with no value ran `shift 2` with one argument left. The
  shift failed, nothing moved, and the loop spun on the same flag forever: a busy loop in a change meant to end one.
- The new `closed_claim` left out `unproven`, `closed`, `reaped` and `finished` records as well as the words `judge()`
  already skips. An `unproven` record (an act that ended without its proof) was judged on main and silently stopped being
  watched.

## The change

- `--days` and `--restore` check that a value follows; without one the command exits 2 at once.
- `closed_claim` uses exactly main's terminal set (`done`, `failed`, `needs-decision`, `paused`), so the sweep leaves out
  no record main would have judged. Nothing in the tree writes `closed`, `reaped` or `finished` status lines.

## Proof

`bash bin/agents/tests/test_liveness_sweep_closed.sh` → 12 ok: the live and the `unproven` seat are judged (2 rows of
304), 302 left alone, a pass forks about 89, and both flags with no value exit 2 inside a 5 s timeout. The head before
this change hung there (rc 124). `bash bin/agents/tests/test_handoff_sweep_cost.sh` still passes.
