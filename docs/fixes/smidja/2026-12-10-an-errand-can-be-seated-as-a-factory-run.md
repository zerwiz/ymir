## smidja · unversioned · 2026-12-10 — an errand can be seated as a factory run

### Why
Smíðja left Ymir for its own repository on 2026-11-19 and nothing in Ymir ran it afterwards: no seat had it, the tree
carried no smithy, and every build went to a free-form pane where "done" was whatever the agent said. It is the factory
engine again: each phase fails by default and the errand's success is read from the run's trace.

### What changed
- The installer installs Smíðja on every seat (`step_smidja`, through `bin/apps/apps.sh`); Gróa's nightly job keeps
  it current. `YMIR_SMIDJA_INSTALL=0` skips it.
- The smithy is stamped into `smidja/` (the smithy's own `scripts/install.py`). Local edits: models resolve online
  first; the test phase runs the errand's `Test command:` or the compliance check; plans and write-ups land in
  `docs/factory/`.
- `bin/agents/eindri-start.sh --factory sdlc` seats a run; `--pane` forces a pane; with neither, a brief with a
  `# Task` and a `Done when:` line takes the factory. The engine side is `src/ymir_runtime/factory.py`.
- The liveness sweep judges a factory seat by its runner's pid, since no agent stands in the pane.

- Models run on the online lane, with the provider key read from the vault at run time. The local rail is only a
  fallback, and the status log names the lane.
- A run's toasts say in plain words what happened; the click opens the run's phase table and starts nothing.

### Faults found in the smithy, fixed upstream
A pi worker loaded every extension on the machine, so on a Ymir seat a turn did not end. The fix is in the smithy's
repository (zerwiz/smidja#21) and is carried in this stamp.

### Proof
- `src/ymir_runtime/tests/test_factory.py` — road choice, model pick, verdict, and a clean exit over a failed gate
  reported as failed.
- `tests/test_smidja_gate.py` — the stamped engine itself: a claim its gate cannot open leaves the phase `fail`.
- One real errand run end to end; its phase table is in the pull request.

## CHANGE LOG

- **2026-12-10** — written with the change.
