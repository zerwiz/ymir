## agents · unversioned · 2026-12-15 — a capped model lane holds the errand instead of killing it

### Why
A capped model lane used to be learned only by the worker dying at start (P-0005). The dispatcher
now reads the lane state before seating; a capped or absent lane writes the errand to
`state/held/<id>` with its reset time and the argv that starts it again, tells the helm once through
the durable wake queue, and makes no worktree, claim or pane. `bin/time/nornir-job-held-lanes.sh`
starts a held errand once its lane opens. The spawner and the engine also read a pane's own refusal,
record the reset time, and hold the errand instead of marking it a dead worker. A model name the
catalogue lacks is refused at the door of the caller (review spawn, council seat, agent-run) with
the nearest listed model named.

### Files
- `bin/agents/lane-hold.sh`
- `bin/agents/eindri-start.sh`
- `bin/agents/einherjar-spawn.sh`
- `bin/agents/eindri-review-spawn.sh`
- `bin/pi/logretta_seat.py`
- `bin/seat/seat-wake.sh`
- `src/ymir_runtime/seat.py`
- `bin/time/nornir-job-held-lanes.sh`
- `bin/agents/tests/test_lane_hold.sh`
- `bin/gates/checks.d/0337-lane-hold.sh`
- `config/cron.yaml.example`
- `.agents/skills/galdr-ymirsystem/assets/eindri-orchestration.md`
- `.agents/skills/galdr-ymirsystem/assets/local-models.md`

### Test
`bash bin/agents/tests/test_lane_hold.sh`
