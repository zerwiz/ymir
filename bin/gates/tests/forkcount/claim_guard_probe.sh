#!/usr/bin/env bash
# probe for forkcount: one push through claim-guard against a home that holds N claims (plan 448, P-0158).
# The guard asks the ledger about the pushed branch only, so its process count must not follow the ledger's size.
set -u
root="$1"
ROOT="$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
z=0000000000000000000000000000000000000000
printf 'refs/heads/work 1111111111111111111111111111111111111111 refs/heads/work %s\n' "$z" \
  | env YMIR_HOME="$root/home" CLAIM_NO_SYNC=1 bash "$ROOT/bin/gates/guards/claim-guard.sh" origin https://example.invalid/o/r.git
