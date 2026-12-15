#!/usr/bin/env bash
# fixture for forkcount: a home with N held claims.
set -euo pipefail
root="$1"; n="$2"
home="$root/home"
mkdir -p "$home/state/claims"
i=1
while [ "$i" -le "$n" ]; do
  d="$home/state/claims/pr_o_r_${i}_123"; mkdir -p "$d"
  printf 'key=pr:o/r#%s\nrole=coder\nstate=held\nseat=other\nerrand=e%s\nstarted=2026-12-15T00:00:00Z\nheartbeat=2026-12-15T00:00:00Z\n' "$i" "$i" > "$d/coder"
  i=$((i + 1))
done
