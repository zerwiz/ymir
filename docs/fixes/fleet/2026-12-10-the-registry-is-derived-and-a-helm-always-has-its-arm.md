# The registry is derived from the machines, and a seat with a helm always owes the arm

**Date:** 2026-12-10 · **Component:** fleet · **Found by:** the map of agents, fleet and models written that day

## What broke

- The fleet registry was typed by hand and had drifted: a CPU seat held the `forge` role, GPU seats did not, and live
  machines read `dark` or `unknown`. Roles decide which units a seat owes, so a wrong role meant missing services.
- `machine-record.sh show` listed no record. The only thing that wrote one was a tick whose cron row existed in the
  shipped template and not in the live schedules, and a `forge` seat did not owe the scheduler at all.
- The boot table gave the arm (`syn-watch`) to `heart` and `dev` only, so a forge seat with a helm had no arm unit.
- Two figures in `.agents/agents` had no link in any harness folder (one in OpenCode's), and nothing failed.
- `valknut-load.sh --check` died on `YMIR_RUNTIME_ROOT: unbound variable`: it no longer sourced `runtime-root.sh`.
- The contract still named a default local model and sent hosted models to OpenCode.

## The fix

- `machine-record.sh` stays the one measurer. It now also reads the rail's `/v1/models` and whether a Ymir tree
  stands there, gains `print`, and runs fed on stdin so another seat can be asked over ssh with no new release.
- `registry-check.sh derive [--write]` asks every seat for its record and derives `state`, `gpu`, `roles` and the
  model lists. What cannot be read is left alone and named.
- `fleet-ensure.sh ensure` writes the record on every raise; `forge` now owes `nornir`.
- A seat whose roster row names a primary that is not retired owes `syn-watch`, whatever its roles.
- `valknut-load.sh --link-agents` generates every harness's agent links; `--check-agents` (and `--check`) fails on a
  missing, wrong or leftover link. The missing links are committed.
- `--check` sources `runtime-root.sh` again, and judges a worktree by its own `.pi/extensions`, not by the pin's.
- `models.md` and `home-and-private-data.md`: online first, local only when every online provider is down; pi for
  both roads; no document says which machine serves a model.

## The test

`bin/fleet/tests/test_registry_derive.py`, `bin/engine/tests/test_arm_where_helm.py`,
`bin/seat/tests/test_agent_links.py`, `bin/seat/tests/test_ext_home_pinned.py`; `bin/fleet/tests/test_job.sh` now isolates itself from a real rail. Each new
file failed before its change.

## Not done

- The live `config/cron.yaml` of each home needs the 15-minute row; a home is the operator's to change.
- No door yet enforces or logs the local fallback of the model law.
- Runbooks and some skill assets still say hosted models go to OpenCode.

## CHANGE LOG

- 2026-12-10 — written with the fix.
- 2026-12-10 — judge rework of PR #1025: this change no longer edits the harness-integration skill asset (its own
  appendix of dated sections waits for its own fold); `docs/features/shared-jobs.md` is folded instead, and the four new
  doors under `bin/` now carry their exec bit (rules-compliance was red on it).
