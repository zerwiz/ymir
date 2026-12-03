#!/usr/bin/env bash
# test_unit_start_limit.sh — a restarting unit without a start limit in [Unit] fails; the rest pass (2026-12-03).
# Fenced: throwaway unit texts under one temp dir; systemd is not touched.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
C="$ROOT/bin/gates/checks/unit-start-limit-check.py"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/start-limit.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }
w() { printf '%b' "$2" >"$TMP/$1"; }

w none.service      '[Unit]\nDescription=x\n\n[Service]\nExecStart=/bin/true\nRestart=always\n'
w service.service   '[Unit]\nDescription=x\n\n[Service]\nStartLimitIntervalSec=600\nStartLimitBurst=5\nRestart=on-failure\n'
w good.service      '[Unit]\nDescription=x\nStartLimitIntervalSec=600\nStartLimitBurst=5\n\n[Service]\nRestart=always\n'
w oneshot.service   '[Unit]\nDescription=x\n\n[Service]\nType=oneshot\nExecStart=/bin/true\n'
w heredoc.sh        'want="[Unit]\nDescription=x\n\n[Service]\nRestart=always\n"\n'
w heredoc-good.sh   'cat >u <<U\n[Unit]\nStartLimitIntervalSec=600\nStartLimitBurst=5\n\n[Service]\nRestart=always\nU\n'

python3 "$C" "$TMP/none.service" >/dev/null; [ $? = 1 ] && ok "no limit: fails" || bad "no limit passed"
python3 "$C" "$TMP/service.service" >/dev/null; [ $? = 1 ] && ok "a limit in [Service] (ignored by systemd): fails" || bad "[Service] limit passed"
python3 "$C" "$TMP/good.service" >/dev/null && ok "a limit in [Unit]: passes" || bad "good unit failed"
python3 "$C" "$TMP/oneshot.service" >/dev/null && ok "a unit that never restarts: passes" || bad "oneshot failed"
python3 "$C" "$TMP/heredoc.sh" >/dev/null; [ $? = 1 ] && ok "a script's unit string without a limit: fails" || bad "heredoc passed"
python3 "$C" "$TMP/heredoc-good.sh" >/dev/null && ok "a script's heredoc with a limit: passes" || bad "good heredoc failed"
python3 "$C" "$ROOT" >/dev/null && ok "every unit the tree ships has its limit" || bad "the tree: $(python3 "$C" "$ROOT" | head -3)"
exit "$fail"
