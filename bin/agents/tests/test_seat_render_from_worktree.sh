#!/usr/bin/env bash
# test_seat_render_from_worktree.sh — seat files rendered from a worker worktree name the PIN, never the worktree
# (P-0139: every later session on the seat loaded a worker branch's role file). Usage: no arguments.
set -u
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
W="$T/repo/.yggdrasil/errand"; PIN="$T/pin"
mkdir -p "$T/home" "$T/ymir/hodd/identity" "$W/.pi" "$W/RULES" "$W/bin/agents" "$W/bin/vault" "$W/.agents/agents" "$PIN/.agents/agents"
cp "$ROOT/bin/agents/seat-identity.sh" "$W/bin/agents/"; cp "$ROOT/bin/vault/hoard-lib.sh" "$W/bin/vault/"
[ -r "$ROOT/bin/gates/loud-stop.sh" ] && { mkdir -p "$W/bin/gates"; cp "$ROOT/bin/gates/loud-stop.sh" "$W/bin/gates/"; }
echo role >"$W/.agents/agents/kvasir-scout.md"; cp "$W/.agents/agents/kvasir-scout.md" "$PIN/.agents/agents/"; echo core >"$PIN/AGENTS.md"
printf 'seats:\n  box:\n    primary: kvasir\n    role: compute\n    role_file: kvasir-scout.md\n' >"$T/ymir/hodd/identity/seats.yaml"
env -u YMIR_PIN_CORE YMIR_HOST=box HOME="$T/home" YMIR_HOME="$T/ymir" YMIR_RUNTIME_DIR="$PIN" SEAT_ROSTER="$T/ymir/hodd/identity/seats.yaml" \
  bash "$W/bin/agents/seat-identity.sh" --install box >"$T/out" 2>&1
f="$T/home/.pi/agent/extensions/.ymir-seat"
if grep -qx "role_file=$PIN/.agents/agents/kvasir-scout.md" "$f" 2>/dev/null; then echo "  ok   the seat file names the pin's role file"
else echo "  FAIL the seat file names a worktree"; cat "$f" "$T/out" 2>/dev/null; echo "test_seat_render_from_worktree: FAIL"; exit 1; fi
# With no built pin, a worktree render is refused, never rendered with the branch's own role file.
H2="$T/home2"; mkdir -p "$H2"
env -u YMIR_PIN_CORE YMIR_HOST=box HOME="$H2" YMIR_HOME="$T/ymir" YMIR_RUNTIME_DIR="$T/no-pin" SEAT_ROSTER="$T/ymir/hodd/identity/seats.yaml" \
  bash "$W/bin/agents/seat-identity.sh" --install box >"$T/out2" 2>&1; rc=$?
if [ "$rc" = 3 ] && [ ! -e "$H2/.pi/agent/extensions/.ymir-seat" ] && grep -q 'refuses to render seat files from a worker worktree' "$T/out2"; then
  echo "  ok   a worktree with no built pin is refused"; echo "test_seat_render_from_worktree: PASS"
else echo "  FAIL a worktree with no built pin was not refused (rc=$rc)"; cat "$T/out2" 2>/dev/null; echo "test_seat_render_from_worktree: FAIL"; exit 1; fi
