## runtime · unversioned · 2026-12-10 — a vanished seat is seated again, once, and the helm is told

The agent audit counted 99 of 105 errand failures as "the pane held no agent". Nothing brought a dead worker
back: the liveness sweep only wrote `failed:`, up to many minutes later. Some of those errands had in fact
finished: their report was filed, their pane was closed, and they were recorded as failed.

### What changed

- New `src/ymir_runtime/reseat.py`. The arm's cycle (every few seconds) looks for a working errand whose pane
  holds no agent. It starts it again from its branch, with a resume note, and writes one wake line to the helm.
- Once only: `state/<id>.reseat` is claimed before anything starts. `stop` claims it too, so a seat closed on
  purpose stays closed. A silent backend judges nobody dead.
- `seat` relaunches once when a first launch produces no agent.
- `bin/agents/eindri-liveness.sh`: an errand with a filed report is recorded `done:`, not `failed:`; before
  writing `failed:` it asks the engine to re-seat.
- `bin/engine/ymir-engine.sh reseat <id>` does it by hand.

### Proof

`cd src && python3 -m unittest ymir_runtime.tests.test_reseat`. Live, 2026-12-10: a test seat's agent was killed;
the cycle claimed the re-seat 5.4 seconds later, a new pane held an agent, the status read `working: re-seated`
and the wake queue held the line. A second kill was not re-seated.

### Not known

Why some launches produce no agent is not established. The relaunch covers it; it does not explain it.

## CHANGE LOG

- 2026-12-10 — written with the errand that built the figures the agent audits called for.
