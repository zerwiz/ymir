#!/usr/bin/env bash
# test_script_audit.sh — each planted silent-death shape is found, clean shell is not, nothing is changed (plan 389).
set -u
ROOT="$(CDPATH='' command cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
A="$ROOT/bin/gates/script-audit.py"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n' "$1"; fail=1; }

cat > "$T/planted.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
one() { :; }
one() { :; }
grep needle haystack
SH
cat > "$T/loose.sh" <<'SH'
#!/usr/bin/env bash
set -u
echo x >> "$STATE_FILE"
echo "parked: $1" >> "$out"
SH
cat > "$T/broken.sh" <<'SH'
#!/usr/bin/env bash
if true; then
SH
cat > "$T/clean.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
trap 'echo "failed at line $LINENO" >&2' ERR
one() { :; }
grep -q needle haystack || true
cat <<'EOF'
one() { :; }
grep inside a heredoc
EOF
SH
before="$(cksum "$T"/*.sh)"
out="$(python3 "$A" --root "$T" --list all)"; rc=$?
[ "$rc" = 0 ] && ok "the scan runs and exits 0 with findings" || bad "rc=$rc"
for want in $'duplicate-function\tplanted.sh:4' $'errexit-no-trap\tplanted.sh:2' $'fatal-bare-grep\tplanted.sh:5' \
            $'unguarded-state-write\tloose.sh:3' $'parks-without-notify\tloose.sh:4' $'syntax-error\tbroken.sh:0'; do
  printf '%s\n' "$out" | grep -qF "$want" && ok "found ${want/$'\t'/ }" || bad "missed ${want/$'\t'/ }"
done
printf '%s\n' "$out" | grep -q 'clean\.sh' && bad "clean shell was reported: $(printf '%s\n' "$out" | grep clean.sh)" || ok "clean shell reports nothing"
[ "$(printf '%s\n' "$out" | tail -1 | grep -cE '^script-audit: OK scanned=4 findings=[0-9]+$')" = 1 ] && ok "the last line is a marker with counts" || bad "no marker"
[ "$(cksum "$T"/*.sh)" = "$before" ] && ok "no scanned file changed" || bad "a file changed"
mkdir "$T/empty"; python3 "$A" --root "$T/empty" >/dev/null 2>&1; [ $? = 2 ] && ok "nothing to scan is not a pass" || bad "empty tree passed"
python3 "$A" --root "$ROOT" bin/records/plan.sh --list duplicate-function | grep -q 'plan.sh:' && bad "plan.sh defines a function twice" || ok "plan.sh defines each function once"

# plan 389 phase 2: the loud-stop helper counts as the ERR trap, and it makes the stop loud without changing it
mkdir "$T/loud"
printf '#!/usr/bin/env bash\nset -euo pipefail\n. "%s/bin/gates/loud-stop.sh" planted-loud\necho before\nfalse\necho after\n' "$ROOT" > "$T/loud/l.sh"
python3 "$A" --root "$T/loud" --list errexit-no-trap | grep -q 'l\.sh' && bad "a script that sources loud-stop.sh was called silent" || ok "sourcing loud-stop.sh counts as the ERR trap"
got="$(YMIR_LOUD_STOP_NOTIFY=0 bash "$T/loud/l.sh" 2>&1)"; rc=$?
{ [ "$rc" = 1 ] && printf '%s' "$got" | grep -q 'planted-loud: stopped at line 5: false (exit 1)' && ! printf '%s' "$got" | grep -q after; } \
  && ok "a planted failure stops where set -e stops, and names its line and command" || bad "loud stop: rc=$rc $got"

# plan 389 phase 5: the hardened folders pass the ward
bash "$ROOT/bin/gates/guards/script-hardening-guard.sh" --scan >/dev/null && ok "every script in a hardened folder stops loudly" || bad "the hardening ward found a silent script"
# plan 389, done means 2: the arm and the workers are hardened folders, and a planted failure is named AND notified
for d in bin/agents/ bin/seat/ bin/voice/ bin/forge/ bin/time/ bin/fleet/; do
  grep -qx "$d" "$ROOT/config/hardened-folders" || bad "$d runs arm or worker scripts and is not a hardened folder"
done
mkdir -p "$T/door/bin/gates" "$T/door/bin/notify"
cp "$ROOT/bin/gates/loud-stop.sh" "$T/door/bin/gates/"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" > "%s/door/told"\n' "$T" > "$T/door/bin/notify/send.sh"; chmod +x "$T/door/bin/notify/send.sh"
printf '#!/usr/bin/env bash\nset -eu\n. "%s/door/bin/gates/loud-stop.sh" planted-door\nfalse\n' "$T" > "$T/door/s.sh"
env -u YMIR_LOUD_STOP_NOTIFY bash "$T/door/s.sh" >/dev/null 2>&1
for _ in $(seq 50); do [ -s "$T/door/told" ] && break; sleep 0.1; done
grep -q 'planted-door stopped at line 4: false (exit 1)' "$T/door/told" 2>/dev/null \
  && ok "a planted failure reaches the notify door with its line and command" || bad "the notify door was not told"
exit "$fail"
