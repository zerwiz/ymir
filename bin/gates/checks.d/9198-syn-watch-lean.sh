#!/usr/bin/env bash
# syn-watch-lean — the standing arm reads the helm lock in its own process, not by forking a shell and an interpreter every cycle (plan 409 §5, 2026-12-12).
gate syn-watch-lean "the standing arm reads the helm lock in process, with the same answer as the Gleipnir library, and its unit carries a budget line" \
     bash -c 'cd "$1/src" && python3 -m unittest -q ymir_runtime.tests.test_watch.SessionOwnerTest && grep -Eq "name: ymir-syn-watch,.*budget: \{ memory_mb: [0-9]+, idle_cpu_pct: [0-9]+ \}" "$1/.agents/config/units.yaml"' _ "$ROOT"
