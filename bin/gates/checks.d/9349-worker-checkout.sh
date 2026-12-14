#!/usr/bin/env bash
# worker-checkout — a worker never commits in the main checkout (P-0037).
gate worker-checkout "a worker's commit in the main checkout is refused, its worktree's and the helm's pass" \
     bash "$ROOT/bin/gates/tests/test_worker_main_checkout.sh"
