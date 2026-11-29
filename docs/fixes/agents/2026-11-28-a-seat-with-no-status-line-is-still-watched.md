## agents · unversioned · 2026-11-28 — a seat with no status line is still watched, and a dead one is named

### Why
The arm judged a worker only when it had a status file (`state/<id>.status`). A launch road may write only the
meta record. Measured on one machine on 2026-11-28: 15 of 34 recent errand records had no status file. The arm
skipped every one of them, so such a worker could die or stop and no wake was raised. A worker waiting on a prompt
was not raised either. The line for a dead worker did not say who it was or what it had left.

### What changed
- `src/ymir_runtime/watch.py` (`errand_wake`) judges a meta record with no status file:
  - **dead**: no agent in the pane, once the seat is older than 10 minutes;
  - **blocked**: herdr reports the agent waiting on a prompt;
  - **silent**: the agent has sat idle for the stall window, counted from the first scan that saw it idle.
- A seat with no status file that filed a report is left to the handoff sweep, which already delivers it.
- Records older than the first scan are not judged (`state/.arm.errand-unspoken-epoch`), so an update raises no
  backlog.
- **Blocked** is raised for seats with a status line too, unless the status already says the worker is waiting. It
  is raised once for each block.
- Each of these lines now ends with who the worker was and what it left, read from git and the report shelf:
  `sindri on claude; left 2 commit(s), no report`.

### Proof
- `src/ymir_runtime/tests/test_watch.py`: 116 tests pass, 9 of them new.
- A read-only run over a copy of one machine's real records, with the live pane list, raised nothing: every seat
  with no status file was either working or had filed a report.

### Still owed
- A worker that herdr calls `working` while it prints nothing is not raised by the arm. `bin/agents/eindri-stall.sh`
  covers a frozen pane.
- Not proven with the arm service running this code, and not on a second machine.

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
