## fleet · unversioned · 2026-12-15 — a placed errand ships its brief, not a path

The judge of PR 1256 found that a request naming a local file (dispatch's `--scout` road passes its `brief.md`) was
shipped to the far machine as the path. That file does not exist there. Dispatch then printed "seated" for an errand
that was placed elsewhere.

### What changed

- `eindri-start.sh`, placement branch: a request that is a readable file is read, and its text is shipped. The sender
  is judged from that text too.
- `eindri-place.sh take`: a shipped text that opens with `-` is handed to `eindri-start` as a request, not as a flag.
- `eindri-dispatch.sh`, scout road: it says `placed <id> on <host>`, `seated <id>`, or that the errand waits.
- `eindri-dispatch.sh`: the brief carries the text of its `plan.md`, which a far machine does not have, and says to use
  the sender where the `data/` and `state/` files are missing.

Known limit: dispatch's ledger and arm on the sending machine still wait for a `state/<id>.done` that a placed errand
writes elsewhere. Its worker reports to the sender; the ledger row is closed by hand.

Test: `bin/fleet/tests/test_fleet_placement.sh`, four new cases, 31/0.
