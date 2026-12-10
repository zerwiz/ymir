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

## Rework — 2026-12-10, the judge's seven items

The judge at head `387d35b` returned NEEDS-REWORK with seven items. Each one is answered here, with the command
that proves it.

| # | The item | What changed |
|---|---|---|
| 1 | the end-to-end run could not be checked (no trace db) | one real errand was run on this seat through the engine's own road, after the smithy was installed here. Run `76e040ca`: 10 phases, every one green, its gates counted, its trace at `$YMIR_HOME/smidja/smidja.db`. The id is in the pull request body |
| 2 | the install had not happened on the seat; no uv | uv installed (`0.13.14`), `bin/apps/apps.sh install smidja` run, and `step_smidja` now STATES its uv dependency: `ensure_uv_for_smidja` fetches uv through `bin/engine/prereq-ensure.sh` before the install and a WARN names the command when it still cannot be had |
| 3 | `tests/test_smidja_gate.py` skipped, and the body counted it as passing | uv is on the seat now, so the test really runs: `Ran 2 tests … OK`, no skips. The pull request body says where it ran and no longer claims a pass that came from a skip. No CI job collects it (`pyproject` `testpaths = ["tests/core"]`) |
| 4 | the stamp carried unmerged `zerwiz/smidja#21` | #21 merged upstream (`81179cd`), and the two files re-stamped from `templates/smidja`: `agent_pi.py` and `agents.py` are byte-identical to smidja `main` now (the stamp was already faithful — it carried the open PR's own commit) |
| 5 | a model and a provider hardcoded (RULES/07) | the four `${SMIDJA_ONLINE_MODEL:-opencode-go/deepseek-v4.1-flash}` defaults are `${SMIDJA_ONLINE_MODEL:-}`; the model is chosen by `factory.pick_model` alone. `factory.VAULT_KEYS` became `VAULT_KEYS_DEFAULT` plus `factory.vault_keys(env)`, which reads `$YMIR_HOME/config/vault-keys.yaml` (`provider: VARIABLE`) over that documented default |
| 6 | the run's write-up said `gates` is a list | `docs/factory/notes/229c706a_verdict-json-flag.md`: the JSON example shows `"gates": "2/2"` and the key table says a string, `"2/2"` or `"—"`, never a list |
| 7 | a forced factory road seated a run that could not start | `_factory_errand` probes `uv` and `pi` before anything is created and refuses with `factory.choose`'s own words ("uv is not on PATH, so the smithy cannot run here"). `tests/test_seat.py::FactoryRoadTest` pins all three cases |

### The run that answers item 1

```bash
bin/apps/apps.sh check smidja            # -> "smidja","green","current 81179cd13fd5"
uv --version                             # -> uv 0.13.14
python3 -m unittest -v tests.test_smidja_gate   # -> Ran 2 tests … OK   (no skips)
bin/engine/ymir-engine.sh factory verdict 76e040ca --json   # -> exit 0, passed: true, gates "2/2" … "1/1"
```

The run's phase table:

| # | phase | owner | status | gates |
|---|---|---|---|---|
| 1 | request | engineer | success | — |
| 2 | plan | planner | success | 2/2 |
| 3 | commit_plan | git | success | — |
| 4 | build | builder | success | 1/1 |
| 5 | test_1 | quality | success | — |
| 6 | review_1 | reviewer | success | 2/2 |
| 7 | commit_build | git | success | — |
| 8 | changes | git | success | — |
| 9 | document | documenter | success | 2/2 |
| 10 | commit_docs | git | success | — |

### A fault found while proving item 1 (not fixed here — it needs a word)

`factory.pick_model` finds no model on a seat whose home has no `config/agents.yaml` and whose environment names
no `SMIDJA_ONLINE_MODEL`: the catalog lists models, but the picker has no candidate to ask about. The refusal is
honest and local ("no model for the smithy on this machine"), and the run above passed `SMIDJA_ONLINE_MODEL`, which
is the documented env road. Whether the smithy should fall back to the catalog's first served model is a decision
about naming a default model, which RULES/07 forbids code from inventing — so it is reported, not guessed.

## CHANGE LOG

- **2026-12-10** — written with the change.
- **2026-12-10** — rework section added: the judge's seven items answered, with the proof commands and the one fault
  found while proving them. Source: the judge's verdict at head `387d35b`, PR #1028.
