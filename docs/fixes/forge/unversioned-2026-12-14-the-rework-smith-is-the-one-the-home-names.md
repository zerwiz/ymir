# The rework smith is the one the home names

**Date:** 2026-12-14 · **Component:** forge (`bin/forge/rework-spawn.sh`)

## What was wrong

Every rework errand ran on pi with the default model, whatever the operator had declared for the Eindri smith.

- `rework-spawn.sh` called the spawn road with `--harness pi` written into the script, and with no model. The spawn
  then fell back to `default_model`.
- The home said otherwise: `config/agents.yaml` names `sindri: { model: opus, harness: claude }`. The judge already
  read its own row (`forseti`) from the home; the rework road did not read one at all.
- On one machine on 2026-12-14, four rework errands in a row ran on the default pi model, and three ended with no
  commit.

## The fix

- The rework smith is read from the home's `sindri` row through `bin/fleet/agents-config.sh`: its harness and its
  model are passed to the spawn as `--harness` and `--model`.
- `YMIR_REWORK_HARNESS` and `YMIR_REWORK_MODEL` override it for one run.
- With no row, the home's harness rule decides, and no model is invented. A bare `/` (a home with no model at all)
  counts as no model.

## Proof

`bash bin/forge/tests/test_rework_spawn.sh` — 64 passed, 0 failed. Seven new cases: the home's harness and model are
passed, no `--harness pi` is assumed, a per-run override wins, and with no `sindri` row the home's rule decides and no
model is passed.
