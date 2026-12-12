#!/usr/bin/env bash
# mimir-bridge-lean — the well bridge holds one embedding model, lets it rest when idle, and stays inside its budget (plan 409 §5, 2026-12-12).
gate mimir-bridge-lean "the well bridge shares one embedding model across agent scopes, lets it rest when idle, reads only the new tail of its log, and holds to its budget line" \
     bash "$ROOT/bin/bridge/tests/test_mimir_bridge_lean.sh"
