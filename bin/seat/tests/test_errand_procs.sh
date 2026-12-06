#!/usr/bin/env bash
# test_errand_procs.sh — a closed seat stops what its worker left in the worktree, and nothing else (2026-12-03).
# Fenced: a temp worktree and the test's own sleeps; nothing outside the temp dir is read or signalled.
#
#   · a daemon started in the worktree after it was born is stopped (TERM)
#   · one that ignores TERM is killed after the grace
#   · a process older than the worktree (the operator's) is left alone
#   · a process outside the worktree is left alone
#   · `list` names them and stops nothing
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
E="$ROOT/bin/seat/errand-procs.py"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/errand-procs.XXXXXX")"
pids=()
trap 'for p in "${pids[@]}"; do kill -9 "$p" 2>/dev/null; done; rm -rf "$TMP"' EXIT  # kill: the fake errands sleep forever; the test must not leave them behind
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }
up() { kill -0 "$1" 2>/dev/null; }

wt="$TMP/wt"; mkdir -p "$wt/sub" "$TMP/elsewhere"
env -C "$wt" sleep 300 & old=$!; pids+=("$old")             # the operator's, older than the worktree
sleep 1.2
printf 'gitdir: %s\n' "$TMP/x" >"$wt/.git"                   # the worktree is born now
sleep 1.2
env -C "$wt/sub" sleep 300 & d1=$!; pids+=("$d1")            # the worker's daemon
env -C "$wt" bash -c 'trap "" TERM; exec sleep 300' & d2=$!; pids+=("$d2")   # one that ignores TERM
env -C "$TMP/elsewhere" sleep 300 & out=$!; pids+=("$out")    # not in the worktree
sleep 0.5

listed="$(python3 "$E" list "$wt")"
printf '%s' "$listed" | grep -q "pid $d1 " && printf '%s' "$listed" | grep -q "pid $d2 " && ok "list names the worker's two" \
  || bad "list: $listed"
printf '%s' "$listed" | grep -qE "pid ($old|$out) " && bad "list named the operator's or an outsider" || ok "list leaves the older and the outside ones out"
up "$d1" && up "$d2" && ok "list stopped nothing" || bad "list stopped something"

python3 "$E" stop "$wt" --grace 1 >"$TMP/out"
sleep 0.3
! up "$d1" && ok "the worker's daemon is stopped" || bad "the daemon still runs"
! up "$d2" && grep -q "kill  pid $d2" "$TMP/out" && ok "a TERM-proof one is killed after the grace" || bad "TERM-proof: $(cat "$TMP/out")"
up "$old" && ok "the process older than the worktree is untouched" || bad "the operator's process was stopped"
up "$out" && ok "the process outside the worktree is untouched" || bad "the outsider was stopped"
python3 "$E" stop "$wt" | grep -q "^nothing" && ok "a second stop finds nothing" || bad "a second stop found more"
exit "$fail"
