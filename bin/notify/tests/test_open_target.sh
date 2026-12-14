#!/usr/bin/env bash
# test_open_target.sh — every kind of target resolves, and every dead one says so (plan 230 §6).
#
# The door under test is the real `bin/notify/open-target.sh`. Nothing is opened and no toast is
# shown: `--dry-run` and `resolve` are the verbs that answer without touching the desktop, which
# is exactly what a headless seat (the heart, a container) can prove.
#
#   bash bin/notify/tests/test_open_target.sh
# Exit: 0 every proof held · 1 a proof failed.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
DOOR="$ROOT/bin/notify/open-target.sh"

FAILED=0
pass() { printf '  ok    %s\n' "$1"; }
fail() { printf '  FAIL  %s%s\n' "$1" "${2:+ — $2}"; FAILED=1; }

TMP="$(mktemp -d)"; PID=""
cleanup() { [ -n "$PID" ] && kill "$PID" 2>/dev/null; rm -rf "$TMP"; }
trap cleanup EXIT

# a gate stand-in, so the yl: kind is proved against something that really answers
GATE_PORT="$(python3 - <<'PY'
import socket
s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()
PY
)"
( cd "$TMP" && exec python3 -m http.server --bind 127.0.0.1 "$GATE_PORT" >/dev/null 2>&1 ) &
PID=$!
for _ in $(seq 1 60); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$GATE_PORT/" && break; sleep 0.05; done

export YMIR_HLIDSKJALF_PORT="$GATE_PORT"
export YMIR_OPEN_TARGET_DRY=1
export YMIR_GIMLE_URL=""             # this seat has no Gimlé until a proof gives it one

# a proof never reaches the desktop: the notifiers on PATH are shims that do nothing
mkdir -p "$TMP/shim"
printf '#!/bin/sh\nexit 0\n' >"$TMP/shim/notify-send"
cp "$TMP/shim/notify-send" "$TMP/shim/omarchy-notification-send"
chmod +x "$TMP/shim/"*
export PATH="$TMP/shim:$PATH"
# an empty home for the proofs that must not read this seat's config
mkdir -p "$TMP/home/config"

printf 'a file\n'
: >"$TMP/note.md"
out="$("$DOOR" resolve file "$TMP/note.md" 2>&1)"; rc=$?
[ "$rc" = 0 ] && pass "an existing file resolves" || fail "an existing file exited $rc" "$out"
case "$out" in *"$TMP/note.md"*) pass "it resolves to the path" ;; *) fail "wrong path" "$out" ;; esac

export YMIR_OPEN_TARGET_FILING=1     # do not bother the hotline from a proof
out="$("$DOOR" resolve file "$TMP/nothing-here.md" 2>&1)"; rc=$?
[ "$rc" = 3 ] && pass "a missing file is refused (exit 3)" || fail "a missing file exited $rc"
case "$out" in *"target missing"*) pass "the refusal says target missing" ;; *) fail "no 'target missing'" "$out" ;; esac

printf 'a plan\n'
out="$("$DOOR" resolve plan 231 2>&1)"; rc=$?
[ "$rc" = 0 ] && pass "plan 231 resolves" || fail "plan 231 exited $rc" "$out"
case "$out" in *plans/231-*.md*) pass "it resolves to the ledger file" ;; *) fail "not the ledger" "$out" ;; esac

out="$("$DOOR" resolve plan 99999 2>&1)"; rc=$?
[ "$rc" = 3 ] && pass "a plan that does not exist is refused"; [ "$rc" = 3 ] || fail "plan 99999 exited $rc"

printf 'a pull request\n'
out="$("$DOOR" resolve pr "https://github.com/zerwiz/ymir/pull/599" 2>&1)"; rc=$?
[ "$rc" = 0 ] && pass "a PR url resolves" || fail "a PR url exited $rc" "$out"
out="$("$DOOR" resolve pr "599" 2>&1)"; rc=$?
[ "$rc" = 3 ] && pass "a bare number is not a PR url" || fail "a bare number exited $rc" "$out"

printf 'a Hlidskjalf route\n'
out="$("$DOOR" resolve yl fleet 2>&1)"; rc=$?
[ "$rc" = 0 ] && pass "a route resolves when the gate answers" || fail "yl: exited $rc" "$out"
case "$out" in *"#/fleet"*) pass "the route rides the gate's port" ;; *) fail "wrong url" "$out" ;; esac

out="$(YMIR_HLIDSKJALF_PORT=9 "$DOOR" resolve yl fleet 2>&1)"; rc=$?
[ "$rc" = 4 ] && pass "a gate that is down is named (exit 4)" || fail "gate down exited $rc"

printf 'the title tells the truth\n'
out="$("$DOOR" toast --title "Meeting digest" --body "3 rows" --dry-run 2>&1)"
case "$out" in *"target=yl:fleet"*"click=$DOOR yl fleet"*) pass "a message with no target opens its app: the local seat, when there is no Gimlé" ;; *) fail "no app click" "$out" ;; esac
out="$(YMIR_HLIDSKJALF_PORT=9 "$DOOR" toast --title "Meeting digest" --body "3 rows" --dry-run 2>&1)"; rc=$?
case "$rc:$out" in "4:"*"(no link)"*"refused"*) pass "with nothing to open it says (no link) and is refused" ;; *) fail "a dead toast was sent" "$rc $out" ;; esac
out="$("$DOOR" toast --title "Digest" --body x --target "file:$TMP/gone.md" --dry-run 2>&1)"
case "$out" in *"(target missing)"*) pass "a message with a dead target says (target missing)" ;; *) fail "no (target missing)" "$out" ;; esac
out="$("$DOOR" toast --title "Digest" --body x --target "file:$TMP/note.md" --dry-run 2>&1)"
case "$out" in *"click=$DOOR"*) pass "a good target carries the click" ;; *) fail "no click" "$out" ;; esac

printf 'a Gimlé surface — the online front (plan 285)\n'
G="https://gimle.test"
out="$(YMIR_GIMLE_URL="$G/" "$DOOR" resolve gimle desk 2>&1)"; rc=$?
[ "$rc" = 0 ] && pass "gimle: resolves when a base is configured" || fail "gimle: exited $rc" "$out"
case "$out" in *"\"$G/desk\""*) pass "the route rides the base" ;; *) fail "wrong url" "$out" ;; esac
out="$(YMIR_HOME="$TMP/home" "$DOOR" resolve gimle desk 2>&1)"; rc=$?
[ "$rc" = 4 ] && pass "gimle: with no base is named (exit 4)" || fail "gimle: unconfigured exited $rc" "$out"
printf 'YMIR_GIMLE_URL="%s"\n' "$G" >"$TMP/home/config/gimle.env"
out="$(unset YMIR_GIMLE_URL; YMIR_HOME="$TMP/home" "$DOOR" resolve gimle desk 2>&1)"
case "$out" in *"$G/desk"*) pass "the base is read from the home's config/gimle.env" ;; *) fail "config not read" "$out" ;; esac

printf 'a dead target never makes a dead click\n'
out="$(YMIR_HLIDSKJALF_PORT=9 YMIR_GIMLE_URL="$G" "$DOOR" resolve yl fleet 2>&1)"; rc=$?
[ "$rc" = 0 ] && pass "yl: falls back to Gimlé when the local gate is down" || fail "no fallback, exit $rc" "$out"
case "$out" in *"$G/#/fleet"*) pass "it carries the route" ;; *) fail "wrong fallback" "$out" ;; esac
out="$(YMIR_HLIDSKJALF_PORT=9 "$DOOR" toast --title "Digest" --target yl:fleet --dry-run 2>&1)"
case "$out" in *"(no link)"*"click=none"*) pass "a target that cannot open says (no link) and carries no click" ;; *) fail "a dead click" "$out" ;; esac
out="$(YMIR_GIMLE_URL="$G" "$DOOR" toast --title "Digest" --dry-run 2>&1)"
case "$out" in *"(no link)"*) fail "Gimlé is configured, yet no link" "$out" ;; *"click=$DOOR gimle"*) pass "with no target, Gimlé is the default" ;; *) fail "no default click" "$out" ;; esac

printf 'what the seat says it can do\n'
out="$(VISUAL="" EDITOR="" "$DOOR" --check 2>&1)"
case "$out" in *"set VISUAL or EDITOR"*) pass "a missing editor is named, with the fallback" ;; *) fail "editor not named" "$out" ;; esac
out="$(VISUAL="" EDITOR="vim" YMIR_OPEN_TARGET_DRY=0 PATH="$TMP/opener:$PATH" bash -c '
  mkdir -p "$1/opener"; printf "#!/bin/sh\necho \"\$1\" >\"$1/xdg\"\n" >"$1/opener/xdg-open"
  printf "#!/bin/sh\nexit 0\n" >"$1/opener/vim"; chmod +x "$1/opener/"*
  "$2" file "$1/note.md"' _ "$TMP" "$DOOR" 2>&1)"
case "$out" in *"with xdg-open"*) pass "a terminal editor cannot answer a click: the file goes to xdg-open" ;; *) fail "a click into a terminal editor" "$out" ;; esac

printf 'the title says what the click opens\n'
out="$("$DOOR" toast --title "Done: the digest" --target "file:$TMP/note.md" --dry-run 2>&1)"
case "$out" in *"Done: the digest — opens the file note.md"*) pass "a file is named" ;; *) fail "the title does not say what opens" "$out" ;; esac
out="$("$DOOR" toast --title "Needs you: a merge" --target "pr:https://github.com/o/r/pull/7" --dry-run 2>&1)"
case "$out" in *"opens pull request #7"*) pass "a pull request is named" ;; *) fail "the PR is not named" "$out" ;; esac

printf 'a click opens, it never starts\n'
out="$("$DOOR" toast --title "t" --exec "touch $TMP/started" --dry-run 2>&1)"
case "$out" in *"click=touch"*) fail "a click would run a command" "$out" ;; *"click=$DOOR "*) pass "a command is not a click; the toast opens its app instead" ;; *) fail "unexpected" "$out" ;; esac
out="$("$DOOR" toast --title "t" --exec "$ROOT/bin/notify/approve.sh abc123; touch $TMP/started" --dry-run 2>&1)"
case "$out" in *"click=$ROOT/bin/notify/approve.sh"*|*"touch"*"click="*"touch"*) fail "a chained command was taken" "$out" ;; *) pass "nothing rides behind the question dialog" ;; esac
out="$("$DOOR" toast --title "t" --exec "$ROOT/bin/notify/approve.sh abc123" --dry-run 2>&1)"
case "$out" in *"opens the question"*"click=$ROOT/bin/notify/approve.sh abc123"*) pass "the question dialog still opens" ;; *) fail "the question is gone" "$out" ;; esac

printf 'the seat says when notify-send is confined\n'
: >"$TMP/profile"
out="$(YMIR_NOTIFY_APPARMOR_PROFILE="$TMP/profile" "$DOOR" --check 2>&1)"
case "$out" in *'"confined"'*"cannot hear a click"*) pass "--check names the AppArmor confinement" ;; *) fail "confinement not reported" "$out" ;; esac
out="$(YMIR_NOTIFY_APPARMOR_PROFILE="$TMP/no-profile" "$DOOR" --check 2>&1)"
case "$out" in *'"free"'*) pass "and says when there is none" ;; *) fail "no free report" "$out" ;; esac

printf 'opening is a verb, not a hope\n'
out="$("$DOOR" file "$TMP/note.md" 2>&1)"; rc=$?
[ "$rc" = 0 ] && pass "a dry open succeeds" || fail "dry open exited $rc" "$out"
case "$out" in *"would open"*) pass "nothing was actually opened" ;; *) fail "an opener ran" "$out" ;; esac

printf 'a waiter lets go (plan 409: the heart held 27 waiters, 7 hours old)\n'
mkdir -p "$TMP/forever"
printf '#!/bin/sh\nexec sleep 600\n' >"$TMP/forever/notify-send"; chmod +x "$TMP/forever/notify-send"
t0=$(date +%s)
PATH="$TMP/forever:$PATH" YMIR_NOTIFY_WAIT_S=2 timeout 20 bash "$ROOT/bin/notify/open-target.sh" __wait notify-send Ymir normal i title body "touch $TMP/clicked" "" >/dev/null 2>&1
took=$(( $(date +%s) - t0 ))
[ "$took" -lt 10 ] && pass "a click nobody gives is waited for YMIR_NOTIFY_WAIT_S, then let go (${took}s)" || fail "the waiter kept waiting" "${took}s"
[ ! -e "$TMP/clicked" ] && pass "letting go opens nothing" || fail "a let-go waiter opened the target" ""
printf '#!/bin/sh\necho default\n' >"$TMP/forever/notify-send"
PATH="$TMP/forever:$PATH" YMIR_NOTIFY_WAIT_S=2 timeout 20 bash "$ROOT/bin/notify/open-target.sh" __wait notify-send Ymir normal i title body "touch $TMP/clicked" "" >/dev/null 2>&1
[ -e "$TMP/clicked" ] && pass "a click inside the wait still opens" || fail "a click was lost" ""
grep -q 'int(os.environ.get("YMIR_NOTIFY_WAIT_S") or 3600)' "$ROOT/bin/notify/open-target.sh" \
  && pass "the D-Bus road lets go after the same wait" || fail "the D-Bus road waits its own time" ""

printf '\n'
[ "$FAILED" = 0 ] && { printf 'open-target: every proof held\n'; exit 0; }
printf 'open-target: a proof FAILED\n'; exit 1
