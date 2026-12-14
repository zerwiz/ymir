# agents · 2026-12-13 — the skill for the arm, Eindri and Cloudroom's own workers

## Files

- `.agents/skills/gna-arm-eindri-dispatch/SKILL.md`: a new skill covering the helm, the arm holders and Eindri, fleet
  wide, and how Cloudroom threads send their own workers.
- `.agents/skills/README.md`: the skill is registered (35 → 36).

## Why

The operator asked on 2026-12-13 for one skill that teaches how the helm and Ymir work with arm holders and Eindri
in Cloudroom, fleet wide. Agents mixed the two roads up that day:

1. **A Cloudroom thread ran `eindri-start.sh`.** It was refused with `no herdr session`. The refusal was correct.
   The operator's word: *"Cloudroom doesn't need to send agents in herdr. That's a Ymir thing."*
2. **Two workers worked the same faults.** A thread told the helm about the faults and also set a worker on them.
   The helm read the tell as a request and dispatched its own Eindri.
3. **`room-cli` hung until it timed out** when the Cloudroom relay dropped.

## Fix

- **Two roads, decided by the seat.** A Ymir session (the helm, pi, a Ymir worker) sends an Eindri with
  `eindri-start.sh` into herdr. A Cloudroom thread sends a Cloudroom child with
  `room-cli thread spawn --parent-self`. It uses `--machine` for another computer and `--new-environment worktree`
  for its own worktree, and it steers and hears back through `room-cli`.
- **One dispatcher per errand, on one road.** Either hand the errand over, or send the worker yourself and tell the
  holder only "record only, do not dispatch". Before sending, check what is already running: `herdr agent list`,
  Ymir's live errands, `claim.sh list --fleet`, and `room-cli thread list --status active`.
- **When room-cli cannot reach Cloudroom:**
  - bound each call with `timeout`;
  - retry a spawn only with the same `--request-id`;
  - tell whoever asked, in plain words, that no worker was started;
  - never fall back to herdr silently. A Local thread may send the Ymir holder an open dispatch request that names
    the Cloudroom error. The holder then decides.

## Not changed

- `bin/agents/eindri-start.sh` and `bin/seat/herdr-run.sh` are unchanged by this note. (Since #1150 the gate seats from
  outside a pane whenever a herdr server answers, and refuses only with a named reason; see
  `docs/fixes/agents/2026-12-14-the-gna-skill-states-the-herdr-gate-as-it-is.md`.) An earlier draft of this PR loosened the gate so that Cloudroom threads could
  seat herdr panes. That change was dropped at the operator's correction, before anything was pushed.

## Proof

- `bin/agents/skill-find.sh` finds the skill by each of `arm`, `helm`, `eindri`, `cloudroom` and `dispatch`, ranked
  first to third. This was checked in a fenced home shelf, because the shared index follows the pin.
- `git diff origin/main...HEAD -- bin/` is empty: no code changed.

## CHANGE LOG

- **2026-12-14** — the counsellor seat (the arm holder), from the judge's item 2 on #1161: the 'Not changed' line no longer states the pre-#1150 gate in the present tense.
