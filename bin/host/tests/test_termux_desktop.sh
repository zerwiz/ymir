#!/usr/bin/env bash
# test_termux_desktop.sh — the phone's desktop door routes every verb to the right script, and the
# installer seats it with both word orders. A fake Termux prefix stands in for the phone: its
# start-desktop and desktop-stop only write down how they were called.
set -uo pipefail
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/host/termux-desktop.sh"
INSTALL="$ROOT/bin/host/termux-desktop-install.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  ok   $1"; }
bad() { fail=$((fail+1)); echo "  FAIL $1"; }
t()   { local d="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (want [$3], got [$2])"; fi; }

P="$T/usr"; mkdir -p "$P/bin"; LOG="$T/calls"
for s in start-desktop desktop-stop; do
  printf '#!/usr/bin/env bash\necho "%s $*" >>"%s"\nexit "${FAKE_RC_%s:-0}"\n' "$s" "$LOG" "${s//-/_}" >"$P/bin/$s"
  chmod 755 "$P/bin/$s"
done
calls() { : >"$LOG"; PREFIX="$P" bash "$DOOR" "$@" >/dev/null 2>&1; echo $? >"$T/rc"; tr '\n' '|' <"$LOG"; }
rc()    { cat "$T/rc"; }

echo "the door: every verb goes where it says"
eq "no verb starts"                    "$(calls)"                    "start-desktop |"
eq "start starts"                      "$(calls start)"              "start-desktop |"
eq "stop stops, and never starts"      "$(calls stop)"               "desktop-stop |"
eq "status checks"                     "$(calls status)"             "start-desktop --check|"
eq "--check checks"                    "$(calls --check)"            "start-desktop --check|"
eq "restart stops, then starts"        "$(calls restart)"            "desktop-stop |start-desktop |"
eq "start passes its flags"            "$(calls start --no-gpu)"     "start-desktop --no-gpu|"
eq "a lone flag means start with it"   "$(calls --no-gpu)"           "start-desktop --no-gpu|"
eq "restart passes flags to the start" "$(calls restart --no-gpu)"   "desktop-stop |start-desktop --no-gpu|"
eq "stop passes its flags"             "$(calls stop --force)"       "desktop-stop --force|"
eq "status passes its flags"           "$(calls status --verbose)"   "start-desktop --check --verbose|"
eq "an unknown verb runs nothing"      "$(calls stopp)"              ""
eq "an unknown verb exits 2"           "$(rc)"                       "2"
eq "help runs nothing"                 "$(calls help)"               ""
eq "help exits 0"                      "$(rc)"                       "0"
t  "help names all four verbs" bash -c "PREFIX='$P' bash '$DOOR' help | grep -q restart && PREFIX='$P' bash '$DOOR' help | grep -q status"
FAKE_RC_desktop_stop=1 calls restart >/dev/null
eq "restart raises even when stop had nothing to lower" "$(tr '\n' '|' <"$LOG")" "desktop-stop |start-desktop |"
FAKE_RC_start_desktop=7 calls start >/dev/null
eq "the start script's exit is the door's exit" "$(rc)" "7"

echo "the door: refusals"
mv "$P/bin/desktop-stop" "$T/stop.aside"
calls stop >/dev/null; eq "a missing desktop-stop exits 3" "$(rc)" "3"
calls restart >/dev/null
eq "restart with no desktop-stop starts nothing" "$(tr '\n' '|' <"$LOG")" ""
mv "$T/stop.aside" "$P/bin/desktop-stop"
cp "$DOOR" "$T/desktop"; ln -s "$T/desktop" "$T/loop-start"
: >"$LOG"; YMIR_DESKTOP_START="$T/loop-start" PREFIX="$P" bash "$T/desktop" start >/dev/null 2>&1
eq "a start script that is this door is refused (exit 3)" "$?" "3"

echo "the installer"
printf '#!/bin/sh\necho old desktop\n' >"$P/bin/desktop"; chmod 755 "$P/bin/desktop"
PREFIX="$P" bash "$INSTALL" --check >/dev/null 2>&1; eq "--check on an old phone reports wrong (exit 1)" "$?" "1"
t "--check changed nothing" grep -q 'old desktop' "$P/bin/desktop"
out="$(bash "$INSTALL" --prefix "$P" 2>&1)"; eq "install exits 0" "$?" "0"
t "install reports 5/5" grep -q 'doors: 5/5 right' <<<"$out"
t "the old desktop is kept aside" bash -c "grep -l 'old desktop' '$P'/bin/desktop.bak-* >/dev/null"
t "desktop is the dispatcher now" cmp -s <(tail -n +2 "$DOOR") <(tail -n +2 "$P/bin/desktop")
eq "desktop-start -> start-desktop" "$(readlink "$P/bin/desktop-start")" "start-desktop"
eq "stop-desktop -> desktop-stop"   "$(readlink "$P/bin/stop-desktop")"  "desktop-stop"
t "start-desktop is untouched" grep -q 'start-desktop \$\*' "$P/bin/start-desktop"
n_bak="$(ls "$P/bin" | grep -c '\.bak-')"
out="$(bash "$INSTALL" --prefix "$P" 2>&1)"
eq "a second install keeps nothing more aside" "$(ls "$P/bin" | grep -c '\.bak-')" "$n_bak"
t "a second install changes nothing" bash -c "! grep -qE '^(seated|linked|kept):' <<<'$out'"
bash "$INSTALL" --prefix "$P" --check >/dev/null 2>&1; eq "--check after install exits 0" "$?" "0"

echo "the seated doors, all four word orders"
seated() { : >"$LOG"; PREFIX="$P" bash "$P/bin/$1" "${@:2}" >/dev/null 2>&1; tr '\n' '|' <"$LOG"; }
eq "desktop stop stops"   "$(seated desktop stop)"   "desktop-stop |"
eq "desktop start starts" "$(seated desktop start)"  "start-desktop |"
eq "stop-desktop stops"   "$(seated stop-desktop)"   "desktop-stop |"
eq "desktop-stop stops"   "$(seated desktop-stop)"   "desktop-stop |"
eq "desktop-start starts" "$(seated desktop-start)"  "start-desktop |"
eq "start-desktop starts" "$(seated start-desktop)"  "start-desktop |"

echo "the installer: refusals"
rm "$P/bin/desktop-start"; printf 'mine\n' >"$P/bin/desktop-start"
bash "$INSTALL" --prefix "$P" >/dev/null 2>&1
t "a file in an alias seat is kept aside, not deleted" bash -c "grep -l '^mine' '$P'/bin/desktop-start.bak-* >/dev/null"
eq "and the alias is linked" "$(readlink "$P/bin/desktop-start")" "start-desktop"
Q="$T/empty"; mkdir -p "$Q/bin"
bash "$INSTALL" --prefix "$Q" >/dev/null 2>&1; eq "a prefix with no desktop scripts exits 3" "$?" "3"
t "and writes nothing" test -z "$(ls -A "$Q/bin")"
bash "$INSTALL" --bogus >/dev/null 2>&1; eq "an unknown argument exits 2" "$?" "2"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
