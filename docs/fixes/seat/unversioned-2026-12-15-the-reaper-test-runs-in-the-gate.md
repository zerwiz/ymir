## seat · unversioned · 2026-12-15 — the reaper test runs in the gate

The judge of PR 1276 found that CI never ran the P-0034 proof: CI runs only `bin/gates/checks.d/*.sh`, and no entry
named the new reaper test.

### What changed

- `bin/gates/checks.d/9354-reaper-spares-live-workers.sh` runs `bin/seat/tests/test_reaper_spares_live_workers.sh`.
- A comment in `bin/seat/seat-audit.sh` named the former `stub:` mark; it now says `swept:`.
- One idle gate stands: #1207's two-look wait (`state/.<id>.handoff-idle`, `EINDRI_HANDOFF_IDLE_SECS`, cleared by
  `seat-reap.sh` `clear_idle`). It won because it was already on main; the branch's own gate was removed.
- The new `stat` and in-place `sed` callers went: the audit asks `ymir_stat` and the test rewrites through a temporary file (RULES/05).
