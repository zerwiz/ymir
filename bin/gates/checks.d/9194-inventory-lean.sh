#!/usr/bin/env bash
# inventory-lean — the inventory reads each text once, answers as a plain scan would, and stays inside its budget (plan 409 §5, 2026-12-12).
gate inventory-lean "the inventory names each door's callers as a plain scan would, reads each text once, and --check stays inside 45 s and 200 MB" \
     bash "$ROOT/bin/gates/tests/test_inventory_lean.sh"
