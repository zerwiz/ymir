## fleet · unversioned · 2026-12-13 — the rework of pull request 1149: help, the claim's close, a seat's kind, DST, the usage

### Why

The judge read the head of pull request 1149 (`aad93a682`) and asked for five items back. Each was a fault of a kind, not
of a line, so each is answered at its class and proved by a test:

1. `bin/fleet/room.py`, `bin/fleet/room_measure.py` and `bin/fleet/tell_all.py` answered no `--help`: the whole-tree
   `bin-help` row was red, `tell_all.py` crashed on the flag and `room_measure.py` ran its measurement.
2. `bin/agents/claim.sh report --done` set `state=done` on ANY key, so a `pr:` (or `branch:`, `plan:`) claim was locked
   against every later rework — proved live: the second `take` of the same PR exited 1.
3. `bin/fleet/room_measure.py` classed an agent as a Cloudroom thread when the word `cloudroom` appeared anywhere in its
   command line, so a Ymir errand whose brief mentioned Cloudroom was counted as a thread (proved on the judge's seat).
4. `bin/fleet/room.py` read a claim's stamp as `mktime(...) - time.timezone`, which is an hour wrong under DST.
5. Usage ranges printed part of the header: `eindri-start.sh` 2,30 hid `--claim` and the governor text; `claim.sh` 2,42
   printed a stray `card:` line.

### What changed

- **`--help` before anything runs.** Each of the three scripts answers `-h`/`--help` with its own docstring, before any
  measurement or message. `bin/gates/help-line.py --check` is clean: 852 judged, 0 lacking.
- **Only a `task:` or `job:` key closes.** `claim.sh report --done` refuses (exit 2) on any other key, says why, and
  names `task:`; a refused `--done` leaves the claim held, and the test proves the next round of the same PR can be
  taken at a new head. The rule is also named in the fixed core (`bin/time/saga-head-core.md`) and on the feature page.
- **A seat's kind is read in order:** `ROOM_THREAD_ID` first, then a `/.yggdrasil/` worktree (a Ymir worker), then the
  executable itself (Cloudroom's own). A word in an argument no longer decides anything.
- **A claim's stamp is read with `calendar.timegm`**, which takes the ISO UTC stamp as UTC; no hour is lost or gained.
- **The usage ranges the change touched print the whole header and nothing else:** `eindri-start.sh` 2,45 (was 2,30),
  `claim.sh` 2,40 (was 2,42), `governor.sh` 2,20 (dropped the trailing blank line).

### Test

`bash bin/fleet/tests/test_room_governor.sh` — 34 cases, 0 failed, including the four new ones: an agent is classified
from a fake `/proc` (cloudroom only in its arguments → other, a `/.yggdrasil/` worktree → ymir, `ROOM_THREAD_ID` →
cloudroom, a Cloudroom executable → cloudroom); `--done` is refused on a `pr:` key and the claim stays open; the next
head of that PR is taken; a claim ten minutes old reads ten minutes old in a zone that is in DST today
(`Australia/Sydney`), where `mktime` minus `timezone` read it seventy minutes old (measured: 4218 s against 600 s).

Also green: `tests/test_claims_ledger.sh` (31), `bin/fleet/tests/test_job.sh` (29),
`bin/agents/tests/test_review_stale_claim.sh` (26), `bin/agents/tests/test_sender_direct.sh` (48),
`bin/engine/tests/test_heavy_slot.sh` (20), `bin/gates/tests/test_bin_help_and_state.sh` (all),
`bin/time/tests/test_saga_head.sh` (41 of 42: *the hook runs the home the session is IN* fails on the judged head too,
before this change). `bin/gates/guards.sh --base origin/main` — no finding in a changed file (one INHERITED lessons-guard
finding, untouched by this push). Not affected, and said so rather than hidden: `bin/gates/tests/test_opencode_launcher.sh`
fails its tmux-fallback case on the judged head as well.

### Files

- `bin/fleet/room.py`, `bin/fleet/room_measure.py`, `bin/fleet/tell_all.py`, `bin/fleet/governor.sh`
- `bin/agents/claim.sh`, `bin/agents/eindri-start.sh`, `bin/time/saga-head-core.md`
- `bin/fleet/tests/test_room_governor.sh`
- `docs/features/fleet-control-and-the-board.md`, `bin/agents/INDEX.md`, `bin/collab/INDEX.md`, `bin/fleet/INDEX.md`,
  `bin/gates/INDEX.md`, `bin/time/INDEX.md` (woven)
