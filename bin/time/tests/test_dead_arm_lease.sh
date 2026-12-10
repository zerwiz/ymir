#!/usr/bin/env bash
# test_dead_arm_lease.sh — a lease row that names a dead pid is NOT a held arm.
# It loads head_arm from the head and feeds it a stub `rodd-arm.sh who`, because the whole head waits on the seat's
# own bootstrap and is too slow for a unit test.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
pass=0; fail=0
ok(){ printf '  ok   %s\n' "$1"; pass=$((pass+1)); }
bad(){ printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '        %s\n' "$2"; fail=$((fail+1)); }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin/time" "$T/bin/voice"
SCRIPT_DIR="$T/bin/time"
eval "$(sed -n '/^head_arm() {/,/^}/p' "$ROOT/bin/time/saga-session-start.sh")"
declare -F head_arm >/dev/null || { echo "head_arm not found in saga-session-start.sh"; exit 1; }
stub() {  # <pid> — a `who` that answers one row naming that pid (field 20) and a heartbeat (field 22)
  printf '#!/usr/bin/env bash\nprintf '"'"'who[1]{seat,role,a,host,b,c,d,e,f,pid,hb}:\\n'"'"'\nprintf '"'"'  "forseti","counsellor","a","thehost","b","c","d","e","f","%s","2"\\n'"'"'\n' "$1" \
    >"$T/bin/voice/rodd-arm.sh"
  chmod +x "$T/bin/voice/rodd-arm.sh"
}
( exit 0 ) & dead=$!; wait "$dead" 2>/dev/null
stub "$dead"; out="$(head_arm)"
case "$out" in *"DEAD"*) ok "a row naming a dead pid reads as DEAD and vacant" ;; *) bad "a row naming a dead pid reads as DEAD and vacant" "$out" ;; esac
case "$out" in *"held by"*) bad "a dead pid is never called held" "$out" ;; *) ok "a dead pid is never called held" ;; esac
stub "$$"; out="$(head_arm)"
case "$out" in *"held by forseti"*) ok "a live pid still reads as held" ;; *) bad "a live pid still reads as held" "$out" ;; esac
printf 'dead-arm-lease: %d passed, %d failed\n' "$pass" "$fail"; [ "$fail" -eq 0 ]
