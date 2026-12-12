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
- **Tests**: `bin/agents/tests/test_workers_board.sh` (14), `tests/test_nornir_queue.py`,
  `bin/fleet/tests/test_fleet_registry.sh` (15). `tests/test_nornir_status.py` still passes.
- **The cloth** (the Allfather, 2026-12-11: right stack, good UI): tokens only, no colour or font at a call site;
  a tone sits on the mark (✓ ✕), and the word stays in bone so every text meets AA (the house `.dim`,
  `--ymir-text-3`, measures 2.99:1 on a panel and is not used here); every button is a 44 px target named verb +
  object; each panel says *live*, *cached* or *down* with the age of its read. `apps/hlidskjalf/tests/
  fleet-views-cloth.test.ts` greps for hard-coded colours and fonts, emoji, small or unnamed buttons, and a 0 drawn
  for an unread value. Measured in Chromium at 1440 and 390 px: 0 text below 4.5:1 (lowest 5.63:1), 19 of 19
  targets at least 44 px, the bronze focus ring on the log button, no page error from these panels.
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

- The house `.dim` class (`--ymir-text-3`) is below AA wherever else it is used. That is the cloth's own, for the
  design steward; this change only avoids it.
- `/api/stream` (SSE) logs a 500 through the Vite dev proxy when the stream hangs up. It is older than this change.
- The workers board answers for its own machine. Landviði merges seats by running the same reader over each road.
- Memory and swap read *unmeasured* on a seat with no watchtower. On the day this was written, only the heart runs
  one.
- Nothing here acts. Go to pane, message, end, start and stop stay with the existing tools behind the arm.

## CHANGE LOG

- 2026-12-11 — added (plan 395 items 17–19, plan 406 §10.4).
