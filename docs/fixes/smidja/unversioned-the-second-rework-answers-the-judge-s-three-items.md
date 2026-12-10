## smidja · unversioned · 2026-12-10 — the second rework answers the judge's three items

### Why
The judge at head `713fedfb` returned NEEDS-REWORK on pull request #1028 with three items: a model literal still
used as a default in `subagents.ts`, a provider named as a default in `factory.py` (the earlier answer to item 5 was
half done), and the errand road still unproven end to end — the earlier run `76e040ca` had no seat record, ran on a
scratch repository from a private seat spec, and woke the helm not once. The full account, with the phase tables and
the wake-queue lines, is the *Second rework* section of
`docs/fixes/smidja/2026-12-10-an-errand-can-be-seated-as-a-factory-run.md`.

### What changed
- `smidja/smidja_data/harness_engineering/subagents.ts` — `FALLBACK_MODEL` (a model id, RULES/07-A) is deleted. The
  model is the parent harness's, else the model the subagent already runs on, else `SMIDJA_SUBAGENT_MODEL` read with
  no default; with none of them the spawn is refused in plain words. The tool description no longer names a model.
- `src/ymir_runtime/factory.py` — `VAULT_KEYS_DEFAULT` is deleted: `vault_keys(env)` reads
  `$YMIR_HOME/config/vault-keys.yaml` and returns an empty table when it is absent. `config/vault-keys.yaml.example`
  ships the shape with no provider as a value; the operator's own file was created in the home, not in this repo.
- `src/ymir_runtime/tests/test_factory.py` — the table is the operator's file and the only source; the template
  names no provider; a lane key comes only from a provider the file names.
- `smidja/smidja_modules/git_helper.py`, `smidja/smidja_simple_sdlc.py`,
  `smidja/smidja_data/prompt_engineering/builder/system.md` — the fault the proof found: a builder that commits its
  own work made `commit_build` fail a run whose work was already landed. `commit_all_or_landed(message, since=…)`
  names that commit instead; a clean tree that did not move still fails. The builder is told to leave git alone.
- `tests/test_smidja_gate.py` — `LandedCommit` pins both halves.
- `docs/features/smidja-factory-errands.md` — the vault-key table is the operator's file and nothing else.

### Proof
```bash
python3 -m unittest ymir_runtime.tests.test_factory          # 25 tests, OK (PYTHONPATH=src)
python3 -m unittest -v tests.test_smidja_gate                # 3 tests, OK (uv present: no skips)
python3 -m unittest ymir_runtime.tests.test_seat.FactoryRoadTest   # 3 tests, OK
bash .agents/skills/galdr-ymirsystem/scripts/compliance-check.sh   # 18 checks, all PASS (config gate clean)
bin/gates/guards/fixes-guard.sh --check                      # ok — the record speaks to the change
```

The road, seated through the door on the real project (`--factory sdlc`), run `9c81b59f`:

```
$ grep -E '^(road|factory|smidja_id|seat|window)=' "$YMIR_HOME/state/factory-road-proof2.meta"
window=w6Z:p1
seat=yes
road=factory
factory=sdlc
smidja_id=9c81b59f

$ bin/engine/ymir-engine.sh factory verdict 9c81b59f --json     # exit 0
{"smidja_id": "9c81b59f", "passed": true, "why": [], "phases": [ … 10 phases, all "success" … ]}

$ grep -n 'Smiðja' "$YMIR_HOME/state/.wake-queue"
332:2026-12-10T19:27:27Z notify errand MEDIUM Smiðja run started: …
333:2026-12-10T19:31:57Z notify errand MEDIUM Smiðja run passed every phase: …
```

The first seated attempt, `c70e09b8`, failed at `commit_build` because the builder had committed its own work; that
is the fault mended above, and both proof seats were closed with `bin/engine/ymir-engine.sh stop … --remove-worktree`.

### Records
- `docs/fixes/smidja/2026-12-10-an-errand-can-be-seated-as-a-factory-run.md` (the long account, second rework)
- `docs/fixes/smidja/unversioned-the-second-rework-answers-the-judge-s-three-items.md` (this note)
- `docs/features/smidja-factory-errands.md`
- `$YMIR_HOME/config/vault-keys.yaml` (private home, shipped there: the provider table this seat already used)

## CHANGE LOG

- **2026-12-10** — written with the second rework, from the judge's verdict at head `713fedfb`, PR #1028.
