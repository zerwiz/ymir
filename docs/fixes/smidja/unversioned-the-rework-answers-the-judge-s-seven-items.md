## smidja · unversioned · 2026-12-10 — the rework answers the judge's seven items

### Why
The judge at head `387d35b` returned NEEDS-REWORK on pull request #1028: the install and the end-to-end trace could
not be shown on a seat a judge could reach, the gate test skipped, the stamp carried an open upstream pull request, a
model was written four times into the smithy's own config, a provider table lived in code, the run's write-up named
the wrong type for `gates`, and a forced factory road seated a run that could not start. All seven are answered
here; the full account, with the phase table of the real run, sits in
`docs/fixes/smidja/2026-12-10-an-errand-can-be-seated-as-a-factory-run.md` under *Rework — 2026-12-10*.

### What changed
- `bin/engine/ymir-install.sh` — `step_smidja` states its uv dependency: `ensure_uv_for_smidja` fetches uv through
  `bin/engine/prereq-ensure.sh` before the apps install and adopts `~/.local/bin`, and a WARN names the command when
  uv still cannot be had. Asset: `.agents/skills/galdr-ymirsystem/assets/installation.md` (row + CHANGE LOG).
- `src/ymir_runtime/factory.py` — `VAULT_KEYS` became `VAULT_KEYS_DEFAULT` plus `vault_keys(env)`, which reads the
  operator's `$YMIR_HOME/config/vault-keys.yaml` (`provider: VARIABLE`) over that documented default (RULES/07).
- `src/ymir_runtime/seat.py` — `_factory_errand` probes `uv` and `pi` before anything is created and refuses a
  forced run with `factory.choose`'s own words.
- `smidja/smidja_smidja_config/smidja.config.yaml` — the four `${SMIDJA_ONLINE_MODEL:-opencode-go/deepseek-v4.1-flash}`
  defaults are `${SMIDJA_ONLINE_MODEL:-}`: no model or provider literal in a tracked config.
- `docs/factory/notes/229c706a_verdict-json-flag.md` — the JSON example and the key table say `gates` is a string
  (`"2/2"` or `"—"`), never a list.
- `docs/features/smidja-factory-errands.md` — the model and vault-key road, and the refusal on a seat without uv.
- The stamp: `zerwiz/smidja#21` merged upstream (`81179cd`); `agent_pi.py` and `agents.py` are byte-identical to
  `templates/smidja` again.

### Proof
- `bin/apps/apps.sh check smidja` → `"smidja","green","current 81179cd13fd5"`; `uv --version` → `0.13.14`.
- `python3 -m unittest -v tests.test_smidja_gate` → `Ran 2 tests … OK`, no skips.
- `bin/engine/ymir-engine.sh factory verdict 76e040ca --json` → exit 0, `passed: true`, ten phases green, gates
  `2/2`, `1/1`, `2/2`, `2/2`.
- `src/`: `python3 -m unittest ymir_runtime.tests.test_factory` → 24 OK; `tests.test_seat.FactoryRoadTest` → 3 OK.
  `python3 -m unittest discover -s ymir_runtime/tests -t .` → 498 ran, the same 16 names fail as on `origin/main`.
- `bash .agents/skills/galdr-ymirsystem/scripts/compliance-check.sh` → all PASS (Rule 07 config gate clean).

## CHANGE LOG

- **2026-12-10** — written with the rework, from the judge's verdict at head `387d35b`.
