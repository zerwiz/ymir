# agents · 2026-12-13 — a dispatch from outside a herdr pane seats its worker, and the skill for the arm and Eindri

## Files

- `bin/agents/eindri-start.sh` — when `HERDR_ENV` is unset but the herdr server answers, the child herdr-run gets
  `HERDR_ENV=1`, and the worker sits in a tab (or the space asked for), never a pane split
- `bin/agents/tests/test_dispatch_outside_pane.sh` — new, fenced: seats from outside a pane in a tab, splits no pane,
  and still refuses when no server answers
- `.agents/skills/gna-arm-eindri-dispatch/SKILL.md` — new skill: the helm, the arm holders and Eindri, fleet wide and
  from Cloudroom
- `.agents/skills/README.md` — the skill registered (35 → 36)

## Why

The operator asked on 2026-12-13 for one skill that teaches how the helm and Ymir work with arm holders and Eindri
in Cloudroom, fleet wide. Three faults were measured that day, and the skill had to carry them:

1. **`eindri-start.sh` from a Cloudroom thread failed.** The error was `error: no herdr session — cannot seat an
   Eindri`. The thread's shell is not inside a herdr pane, so `HERDR_ENV` is unset, although the herdr server runs.
   `eindri-start.sh` already reaches herdr by its socket when it is launched outside a pane (from a unit or a cron).
   But `herdr-run.sh eindri` gates on `HERDR_ENV=1`, which asks "is this shell inside herdr?" and not "does a server
   answer?". `einherjar-spawn.sh` and `src/ymir_runtime/backend.py` already make that same distinction.
2. **Two workers on the same faults.** A thread told the helm about the faults and dispatched a worker itself. The
   helm read the tell as a request and dispatched another.
3. **`room-cli` hung until it timed out** when the Cloudroom relay dropped.

## Fix

- In `eindri-start.sh`, just before the herdr seat: when herdr is installed, `HERDR_ENV` is not `1` and
  `herdr workspace list` answers, the script exports `HERDR_ENV=1` for the child and sets the seat to `--tab`
  (unless `--space` was asked for). Outside a pane, `herdr pane current` names the **focused** pane. That is the
  operator's pane, so a pane split would land beside whatever he is looking at. A tab does not take focus. When no
  server answers, nothing changes: herdr-run still refuses, named.
- `herdr-run.sh` itself is unchanged. Its `available` verb keeps its meaning ("is this shell inside herdr?"), and
  its `run` verb keeps running inline outside herdr.
- The skill teaches one dispatcher per errand (hand it over, **or** dispatch and then tell the holder "record only,
  do not dispatch"), the checks to make before dispatching (`herdr agent list`, the live errands, `claim.sh list
  --fleet`, `--pr`/`--plan` claims), and how to work when the relay is down: bound `room-cli` with `timeout`, retry a
  spawn only with the same `--request-id`, and use Ymir's own roads, which do not pass through Cloudroom.

## Proof

- `bash bin/agents/tests/test_dispatch_outside_pane.sh` — 4 ok. Without the fix, the first case fails with the
  measured `no herdr session` error: herdr-run's gate is unchanged, and nothing else sets `HERDR_ENV`.
- `bash bin/seat/tests/test_seat_launch_and_names.sh` — 8 ok (a dispatch inside a pane is unchanged).
- `bash bin/agents/tests/test_sender_direct.sh` — 48 ok, 0 failed.
- `bin/agents/skill-find.sh` finds the skill for each of `arm`, `helm`, `eindri`, `cloudroom` and `dispatch`, ranked
  1 to 3 (checked in a fenced home shelf, because the shared index follows the pin).

## Not changed

- The engine road (`--id`, `src/ymir_runtime/`) already gates on the server, not on `HERDR_ENV`.
- The sender of a dispatch from a thread is whatever `sender.sh` proves. The skill tells the thread to pass
  `--sender`.

## CHANGE LOG

- **2026-12-14** — the heart's PR loop, landing this through #1169: the skill and its README row reached main first, through #1161 and #1167. Main's newer text is kept, which says a Cloudroom thread sends Cloudroom children. This branch now lands only the `eindri-start.sh` change for units and cron, and its test. The test sets `YMIR_GOVERNOR=off`, because main's governor (#1149) would otherwise refuse a held test machine.
