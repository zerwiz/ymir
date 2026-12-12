# The repeated-work scan: work done by hand again and again becomes a proposed room

## What went wrong

The session scanner (#1029) counts what fails, and the errand reports are read one at a time. Nothing looked for the
same work done again and again: the arm drained its wakes by hand on 20 of the last 30 days, and a batch of errands
was gathered by hand on 10. Plan 259 §15.8 asks for a scan that turns such work into loops, each shown as a card the
operator can accept, filed through the plane's API when it exists and as a proposal in the home until then.

## What changed

- `bin/records/loop-scan.py read [--json] [--fleet]` reads the scanner's outbox (house doors run by hand, outside
  errands), the session index (the same ask on many days) and the errand reports (the same errand sent again), and
  proposes each as a room in the shape of plan 259 §4.1 with its evidence and a schedule read from when it was done.
  It leaves out the plumbing, the gates and tests, other repositories' helpers, work already scheduled or proposed,
  and the seat's own ignore list (`<home>/config/loop-scan.ignore`).
- `loop-scan.py accept <id>` files one proposal as `<home>/bilskirnir/proposals/<id>/` through `home-sync.sh begin`
  and `ship` with named paths; it refuses an unknown id or one already filed (exit 3). The plane has no filing door
  yet, which the answer says.
- Hlidskjalf: `GET /api/scans/loops` and `POST /api/scans/loops/accept` (behind `ownWindowOnly`), and the gate's
  *Repeated work* tab: one card per proposal with *File this room as a proposal*.

## Proof

- `bin/records/tests/test_loop_scan.sh` (gate `loop-scan`): 23 checks, fenced in a temp home with a stub home-sync.
- `bun test apps/hlidskjalf/server/scans.test.ts`: 7 pass, among them the write ward, the id check, 409 on a refusal.
- Live on the dev seat over 120,964 collected calls: 11 proposals, the strongest the wake drain on 20 days.
- In Chromium over DevTools at 1440 and 390 px with fixture data: one proposal filed through the stub (begin, then
  ship with three named paths), no page errors, axe 0 violations, every control at least 44 px.

## CHANGE LOG

- 2026-12-12 — written with the scan (errand `bilskirnir-scans`, plan 259 track D).
