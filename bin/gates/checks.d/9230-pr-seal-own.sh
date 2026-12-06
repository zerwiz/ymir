#!/usr/bin/env bash
# pr-seal-own — the author's road: every refusal of the door a worker uses on its own pull request.
#
# RULES/08 (2026-12-05): a worker may seal only its own errand's pull request, only where the registry
# grants it. A door nobody proves is a door that opens by accident.
gate pr-seal-own "a worker's own-PR door refuses everything but its own clean, granted PR" \
     bash "$ROOT/bin/agents/tests/test_pr_seal_own.sh"
