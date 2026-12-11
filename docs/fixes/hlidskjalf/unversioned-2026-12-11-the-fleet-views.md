## hlidskjalf · unversioned · 2026-12-11 — the fleet views: workers, loops and seats (plan 395 items 17–19)

### Why

Plan 406 §10.4 asks for Ymir's side of Landviði. Its Workers, Loops and Fleet apps are the views plan 395 planned
inside Hlidskjalf (items 17–19), so the data is built once, in the gate, and both windows read it. Before this change
the hall had no single answer to three questions. What is every worker on this machine doing, on which branch, with
which PR? Which scheduled run failed, with what exit, and what did it print? How does each seat stand: road, arm, pin,
memory?

### What changed

- **`bin/agents/workers-board.py`** (new): the parallel-agents board. It joins the `/api/agents` connector's live
  panes with the errand ledger (`<state>/<id>.meta`, `.status`), then adds what was missing: the last tool call from
  the agent's own session file, the branch from git, the PR from the errand's claims, and the project from the origin.
- **`bin/time/nornir-status.py`**: every JSON row now carries `last_run`, `last_fail`, `exit_code`, `note` and
  `next_run`. `--tail N` adds the last run's own output from this seat's log. The rows and verdicts it had are
  unchanged.
- **`bin/time/nornir-cron-start.sh --last`**: a sixth column, the exit of the last finished run (from the `cron done
  rc=` line). An older seat that prints five columns still reads; its clean exits say `unmeasured`.
- **`bin/fleet/fleet-registry.sh`** (new): one row per seat. It joins the roads record, `rodd-arm.sh who`,
  Himinbjörg's `/doors/host` and `/doors/services`, the seat's herdr panes, the registry's derived `state`/`gpu`
  (#1025) and the seat's canary verdict (#1033). Remote seats are read only with `--probe`, over the existing road.
- **Hlidskjalf**: `/api/views/workers`, `/api/views/loops`, `/api/views/fleet` (`?probe=1`), each a bounded, cached
  carrier (`viewDoor`). Three panels in `src/components/FleetViews.tsx`: Workers and Fleet registry on the Fleet page,
  the Review queue on the Cron page.
- **Tests**: `bin/agents/tests/test_workers_board.sh` (13), `tests/test_nornir_queue.py`,
  `bin/fleet/tests/test_fleet_registry.sh` (15). `tests/test_nornir_status.py` still passes.
- **Docs**: `docs/features/the-fleet-views.md` writes the three JSON shapes for Landviði's apps, and the catalogue
  entry `06-110-the-fleet-views.md`.

### Built on, not beside

- `/api/agents` and its pane-to-errand match are reused as they are. The board reads the connector's output.
- `nornir-status.py` (plan 365) stays the one resolver for the schedule. The queue is its answer with more facts.
- `fleet-status.sh` and its roads record stay the road's measurer. The registry reads the record and asks only
  read-only doors.
- `ymir sessions` (#1029) is the history of sessions and failures, not the panes standing now, so it is not the
  board's source. Glitnir's `/api/reviews` (#1018) stays the review state of a PR.

### Not done

- The workers board answers for its own machine. Landviði merges seats by running the same reader over each road.
- Memory and swap read *unmeasured* on a seat with no watchtower. On the day this was written, only the heart runs
  one.
- Nothing here acts. Go to pane, message, end, start and stop stay with the existing tools behind the arm.

## CHANGE LOG

- 2026-12-11 — added (plan 395 items 17–19, plan 406 §10.4).
