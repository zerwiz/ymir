#!/usr/bin/env bash
# fleet-doors-deps — every package a deployed fleet door imports is declared in the manifest ~/.fleet installs (2026-12-12).
gate fleet-doors-deps "every package a deployed fleet door imports is declared and locked in the fleet doors' manifest" \
     bash "$ROOT/bin/fleet/tests/test_fleet_doors_deps.sh"
