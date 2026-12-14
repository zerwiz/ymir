## seat · unversioned · 2026-12-15 — the sweep's note is marked `swept:`, and the reaper test is hermetic

PR 1276's `whole-tree` gate was red. The mocks scan refuses the word `stub` in shipped code under `bin/`, and the new
report marker was `stub:` (written in `eindri-handoff.sh`, read in `eindri-handoff.sh` and `seat-audit.sh`).
Separately, `test_reaper_spares_live_workers.sh` failed 2 cases in a clean shell: the idle stamp it ages is now reset
when it is older than the seat's `.meta`, and the test wrote `.meta` just before. In a seat's own shell it also
inherited `YMIR_HOME`, so the helm state resolved to the live one.

### What changed

- The marker is `swept:` wherever it is written and read (`eindri-handoff.sh`, `seat-audit.sh`, the test, and the
  docs that name it). The wake line says "the sweep's note at <path>".
- The test ages `.meta` with the status, and unsets the seat's home and state variables at the top.

Test: `.agents/tests/mocks-scan.test.sh` (the shipped tree passes its own scan); `test_reaper_spares_live_workers.sh`
13 ok, 0 failed (2 failed before, in a clean shell); `test_handoff_idle_stamp.sh` 3/0; `test_review_seat_verdict.sh`
6/0.
