#!/usr/bin/env bash
# test_browser_door.sh — plan 373: the Playwright launcher, the seat writer, and Huginn's door (no docker, no network).
# Usage: test_browser_door.sh · Exit: 0 all pass · 1 a failure.
set -u
HERE="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
ROOT="$(readlink -f "$HERE/../../..")"
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
# Out of any seat, so the default args below are exact even when the test runs inside a seat (plan 459, fix 4).
export TMPDIR="$TMP" XDG_STATE_HOME="$TMP/state"; unset YMIR_PLAYWRIGHT_OUTPUT_DIR
L="$ROOT/bin/seat/playwright-mcp-launch.sh"
printf 'test_browser_door\n'

# launcher: finds the newest revision, refuses when none
mkdir -p "$TMP/b/chromium_headless_shell-1248/x" "$TMP/b/chromium_headless_shell-1254/x"
for r in 1248 1254; do printf '#!/bin/sh\n' >"$TMP/b/chromium_headless_shell-$r/x/chrome-headless-shell"; chmod +x "$TMP/b/chromium_headless_shell-$r/x/chrome-headless-shell"; done
out=$(PLAYWRIGHT_BROWSERS_PATH="$TMP/b" bash "$L" --shell)
case "$out" in *1254*) ok "launcher resolves the newest headless-shell revision" ;; *) bad "newest revision" "$out" ;; esac
out=$(PLAYWRIGHT_BROWSERS_PATH="$TMP/none" bash "$L" --check); rc=$?
{ [ "$rc" = 1 ] && case "$out" in *missing*"npx playwright install chromium-headless-shell"*) true ;; *) false ;; esac; } \
  && ok "missing shell: --check is red and names the fetch command" || bad "missing shell check" "rc=$rc $out"
out=$(PLAYWRIGHT_BROWSERS_PATH="$TMP/none" bash "$L" 2>&1 </dev/null); rc=$?
{ [ "$rc" = 1 ] && case "$out" in *REFUSED*) true ;; *) false ;; esac; } && ok "missing shell: the door refuses to start" || bad "refusal" "rc=$rc $out"
out=$(YMIR_PLAYWRIGHT_SHELL="$TMP/b/chromium_headless_shell-1248/x/chrome-headless-shell" bash "$L" --shell)
case "$out" in *1248*) ok "YMIR_PLAYWRIGHT_SHELL overrides the search" ;; *) bad "override" "$out" ;; esac
grep -q 'playwright/mcp@\$VERSION' "$L" && ! grep -q '@latest' "$L" && ok "the server version is pinned, never latest" || bad "pin"

# launcher: the kept profile (plan 398 F4) — off by default, opt in by a directory of the agent's own
S="$TMP/b/chromium_headless_shell-1254/x/chrome-headless-shell"
out=$(YMIR_PLAYWRIGHT_SHELL="$S" bash "$L" --print-args)
[ "$out" = "$(printf -- '--headless\n--isolated')" ] && ok "default: headless and in memory (--isolated), as before" || bad "default args" "$out"
out=$(YMIR_PLAYWRIGHT_SHELL="$S" YMIR_PLAYWRIGHT_PROFILE="$TMP/agent-profile" bash "$L" --print-args)
{ [ "$out" = "$(printf -- '--headless\n--user-data-dir\n%s' "$TMP/agent-profile")" ] && [ -d "$TMP/agent-profile" ] \
  && [ "$(stat -c %a "$TMP/agent-profile")" = 700 ]; } && ok "a named profile is kept, made private (700), and replaces --isolated" || bad "profile args" "$out"
out=$(YMIR_PLAYWRIGHT_SHELL="$S" YMIR_PLAYWRIGHT_PROFILE="$TMP/agent-profile" YMIR_PLAYWRIGHT_HEADED=1 bash "$L" --print-args)
[ "$out" = "$(printf -- '--user-data-dir\n%s' "$TMP/agent-profile")" ] && ok "HEADED=1 opens a window for the one sign-in by hand" || bad "headed" "$out"
out=$(YMIR_PLAYWRIGHT_SHELL="$S" HOME="$TMP/home" YMIR_PLAYWRIGHT_PROFILE="$TMP/home/.config/chromium" bash "$L" --print-args 2>&1); rc=$?
{ [ "$rc" = 1 ] && case "$out" in *REFUSED*) true ;; *) false ;; esac; } && ok "the operator's own browser profile is refused" || bad "own-profile refusal" "rc=$rc $out"
out=$(YMIR_PLAYWRIGHT_SHELL="$S" YMIR_PLAYWRIGHT_PROFILE="relative/dir" bash "$L" --print-args 2>&1); rc=$?
[ "$rc" = 1 ] && ok "a relative profile path is refused" || bad "relative refusal" "rc=$rc $out"

# launcher: the seat's own state dir is the output dir, and so an allowed root (plan 459, fix 4)
SEATS="$TMP/state/ymir/seats"; mkdir -p "$SEATS/seat-a/tmp/claude-1000/s/1/scratchpad" "$SEATS/seat-b/tmp"
out=$(TMPDIR="$SEATS/seat-a/tmp" YMIR_PLAYWRIGHT_SHELL="$S" bash "$L" --print-args)
[ "$out" = "$(printf -- '--headless\n--isolated\n--output-dir\n%s' "$SEATS/seat-a")" ] \
  && ok "in a seat, its own state dir (holding the scratchpad) is the output root" || bad "seat output dir" "$out"
case "$out" in *seat-b*|*"--allow-unrestricted-file-access"*) bad "no sibling seat and no unrestricted access" "$out" ;;
  *) ok "no sibling seat's dir and no unrestricted file access" ;; esac
out=$(TMPDIR="$SEATS/../../../outside" YMIR_PLAYWRIGHT_SHELL="$S" bash "$L" --print-args)
case "$out" in *--output-dir*) bad "a TMPDIR outside the seats adds no root" "$out" ;; *) ok "a TMPDIR outside the seats adds no root" ;; esac
out=$(YMIR_PLAYWRIGHT_OUTPUT_DIR="$HOME" YMIR_PLAYWRIGHT_SHELL="$S" bash "$L" --print-args 2>&1); rc=$?
[ "$rc" = 1 ] && ok "an output root as wide as \$HOME is refused" || bad "wide root refusal" "rc=$rc $out"
# the override may only narrow, inside the seat's own dir, after `..` and symlinks resolve (review of PR #1309, item 3)
FH="$TMP/fakehome"; mkdir -p "$FH/.ssh"
refuse_out() {  # <label> <override> [TMPDIR]
  local o r
  o=$(HOME="$FH" TMPDIR="${3:-$SEATS/seat-a/tmp}" YMIR_PLAYWRIGHT_OUTPUT_DIR="$2" YMIR_PLAYWRIGHT_SHELL="$S" bash "$L" --print-args 2>&1); r=$?
  { [ "$r" = 1 ] && case "$o" in *REFUSED*) true ;; *) false ;; esac; } && ok "$1" || bad "$1" "rc=$r $o"
}
refuse_out "an output root of \$HOME/.ssh is refused" "$FH/.ssh"
refuse_out "an output root of \$HOME/.. is refused" "$FH/.."
refuse_out "a sibling seat's dir is refused" "$SEATS/seat-b"
refuse_out "a sibling seat reached by .. from this seat is refused" "$SEATS/seat-a/../seat-b/tmp"
ln -s "$FH/.ssh" "$SEATS/seat-a/tmp/to-ssh"
refuse_out "a symlink in this seat that points at \$HOME/.ssh is refused" "$SEATS/seat-a/tmp/to-ssh"
refuse_out "outside a seat, no output root may be named" "$SEATS/seat-a/tmp" "$TMP/not-a-seat"
out=$(TMPDIR="$SEATS/seat-a/tmp" YMIR_PLAYWRIGHT_OUTPUT_DIR="$SEATS/seat-a/tmp/shots/./" YMIR_PLAYWRIGHT_SHELL="$S" bash "$L" --print-args 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$out" = "$(printf -- '--headless\n--isolated\n--output-dir\n%s' "$SEATS/seat-a/tmp/shots")" ] \
  && ok "a dir inside this seat's own state dir is allowed, named canonically" || bad "a dir inside this seat's own state dir is allowed" "rc=$rc $out"

# seat writer: raw a2abridge becomes the session wrapper; the browser door is in the set
SRC="$TMP/adapter.json"
cat >"$SRC" <<J
{"mcpServers":{"a2abridge":{"command":"/x/.a2abridge/bin/a2abridge","args":["bridge","-bind","127.0.0.1:8391"],"env":{"A2A_DIRECTORY":"http://127.0.0.1:7777"}}}}
J
out=$(YMIR_MCP_ADAPTER="$SRC" YMIR_FIRECRAWL_URL=http://127.0.0.1:3999 bash "$ROOT/bin/bridge/mcp-config.sh" harness claude)
echo "$out" | python3 -c '
import json,sys
d=json.load(sys.stdin)["mcpServers"]
assert d["a2abridge"]["command"].endswith("a2a-bridge-session.sh"), d["a2abridge"]
assert d["a2abridge"]["args"]==[] and d["a2abridge"]["env"]["A2A_DIRECTORY"], d["a2abridge"]
assert d["playwright"]["command"].endswith("playwright-mcp-launch.sh"), d["playwright"]
assert d["firecrawl"]["env"]["FIRECRAWL_API_URL"]=="http://127.0.0.1:3999", d["firecrawl"]
' 2>"$TMP/err" && ok "seat set: session-wrapper a2abridge, playwright door, configured Firecrawl address" || bad "seat set" "$(cat "$TMP/err")"

# Huginn's door: down with road none; borrow reported as borrowed; refuses a worktree
H="$ROOT/bin/fleet/huginn-web.sh"
out=$(YMIR_HOME="$TMP/home" YMIR_FIRECRAWL_URL=http://127.0.0.1:9 YMIR_SEARXNG_URL=http://127.0.0.1:9 bash "$H" status)
case "$out" in *'"firecrawl","down","http://127.0.0.1:9","none"'*) ok "status: Firecrawl down, road none" ;; *) bad "down row" "$out" ;; esac
mkdir -p "$TMP/borrow"; ( cd "$TMP/borrow" && python3 -m http.server 18741 --bind 127.0.0.1 >/dev/null 2>&1 & echo $! >"$TMP/pid" ); sleep 1
out=$(YMIR_HOME="$TMP/home" YMIR_FIRECRAWL_URL=http://127.0.0.1:9 YMIR_FIRECRAWL_BORROW_URL=http://127.0.0.1:18741 bash "$H" status)
kill "$(cat "$TMP/pid")" 2>/dev/null
case "$out" in *'"firecrawl","up","http://127.0.0.1:18741","borrowed"'*) ok "status: a borrowed Firecrawl is named borrowed" ;; *) bad "borrowed row" "$out" ;; esac
mkdir -p "$TMP/wt/.yggdrasil/x"; : >"$TMP/wt/.yggdrasil/x/docker-compose.yaml"
out=$(YMIR_HOME="$TMP/home" YMIR_FIRECRAWL_URL=http://127.0.0.1:9 YMIR_FIRECRAWL_DIR="$TMP/wt/.yggdrasil/x" bash "$H" up 2>&1); rc=$?
{ [ "$rc" = 1 ] && case "$out" in *"main checkout"*|*"docker is not installed"*) true ;; *) false ;; esac; } && ok "up refuses a worktree checkout" || bad "worktree refusal" "rc=$rc $out"
printf 'test_browser_door: %s passed, %s failed\n' "$pass" "$fail"; [ "$fail" = 0 ]
