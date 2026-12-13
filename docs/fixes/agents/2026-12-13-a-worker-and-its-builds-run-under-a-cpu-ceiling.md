## agents · 2026-12-13 · 2026-12-13 — a worker and its builds run under a CPU ceiling

### Why
Plan 421 phase 1. On 2026-12-13 a 16-core desk reached load 22: several workers' type-checks ran at once and an idle worker's headless browser burned about 130% CPU for an hour, with nothing between them and the desk. New bin/agents/build-nice.sh -- <command> runs a heavy step in a systemd user scope with CPUWeight=20, CPUQuota of half the machine's cores (sized from getconf, since nproc counts a cgroup quota as cores), IOWeight=20 and nice 15; without systemd-run or a user bus it falls back to nice -n 15 ionice -c3, on macOS to nice plus taskpolicy -b; inside a worker's ceiling scope the step stays in that scope. Output and exit code pass through. bin/seat/agent-scope.sh gains --ceiling (the same properties, from build-nice.sh props, plus nice and YMIR_CEILING_SCOPE), --errand/--pane (a per-scope record) and adopt (a running process tree into a new scope via StartTransientUnit). The Eindri road starts the whole worker in such a scope: herdr-run.sh wraps the sdk-tui, OpenCode and pane-run launches and adopts the harness herdr spawns with agent start --kind; eindri-start.sh's tmux fallback and agent-run.sh wrap theirs. The fixed core names the wrapper for heavy steps. Test: bin/agents/tests/test_build_nice.sh, bin/seat/tests/test_worker_scope_reap.sh (fail before: no wrapper, no --ceiling).

### Files
- `bin/agents/build-nice.sh`
- `bin/seat/agent-scope.sh`
- `bin/seat/herdr-run.sh`
- `bin/agents/eindri-start.sh`
- `bin/agents/agent-run.sh`
- `bin/time/saga-head-core.md`
- `bin/agents/tests/test_build_nice.sh`