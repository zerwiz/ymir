#!/usr/bin/env bash
# test_eir_bounds.sh — the three rows heimdall owed night after night (2026-12-13).
#
#   1. CLAUDEHOOKS  the surface judged and mended EVERY harness to read the claude rows (168 s under load), so
#                   the mend outlived Gróa's 300 s cap. It now asks for the claude section alone, bounded, and
#                   a check that does not answer is red, never green.
#   2. RUNTIMEPIN   an unregistered unit is cleared only by a register row: the mend says so at once instead of
#                   installing the pin's dependency closure first.
#   3. NORNIR       an off machine is waited for once per minute, not once per reading.
#
# Everything is stubbed in a temp dir. Usage: test_eir_bounds.sh     Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
EIR="$ROOT/bin/agents/eir-doctor.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/ymirhome"; mkdir -p "$HOME" "$YMIR_HOME"   # allow-home-default: fenced in a temp dir
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }
fns() { local n; for n in "$@"; do awk -v n="$n" 'index($0, n "()") == 1 { p=1 } p { print } p && /(^}|; }$)/ { exit }' "$EIR"; done; }

mkdir -p "$T/tree/bin/agents" "$T/tree/bin/seat" "$T/tree/bin/engine" "$T/stub"
printf '#!/usr/bin/env bash\n' >"$T/stub/claude"; chmod +x "$T/stub/claude"
export PATH="$T/stub:$PATH"

# ── 1. claudehooks ──
printf 'claudehooks:\n'
cat >"$T/tree/bin/seat/harness-extensions-install.sh" <<S
#!/usr/bin/env bash
echo "\$*" >>"$T/installer.calls"
[ -f "$T/installer.hang" ] && sleep 20
[ -f "$T/installer.stale" ] && echo '  "claude-md-excludes","stale","x"'
exit 0
S
chmod +x "$T/tree/bin/seat/harness-extensions-install.sh"
{ fns have bounded; fns claude_hooks_check s_claudehooks f_claudehooks; } >"$T/claude_fns.sh"
claude_run() { SCRIPT_DIR="$T/tree/bin/agents" bash -c 'CLAUDE_HOOKS_BOUND="${BOUND:-30}"; . "$0"; "$1"' "$T/claude_fns.sh" "$1"; }
claude_run s_claudehooks && ok "no stale claude row is green" || bad "no stale claude row is green"
claude_run f_claudehooks >/dev/null 2>&1
[ "$(cat "$T/installer.calls")" = "$(printf -- '--check --only claude\n--only claude\n--check --only claude')" ] \
  && ok "check and mend ask for the claude section alone" || bad "check and mend ask for the claude section alone" "$(cat "$T/installer.calls")"
touch "$T/installer.stale"
claude_run s_claudehooks && bad "a stale claude row is red" || ok "a stale claude row is red"
rm -f "$T/installer.stale"; touch "$T/installer.hang"
s=$SECONDS
BOUND=2 claude_run s_claudehooks && bad "a check that does not answer is red" || ok "a check that does not answer is red"
[ $((SECONDS - s)) -lt 15 ] && ok "and it is cut at the bound" || bad "and it is cut at the bound" "$((SECONDS - s)) s"

# the real installer: --only claude prints no other harness's row, and refuses an unknown section
out="$(bash "$ROOT/bin/seat/harness-extensions-install.sh" --check --only claude 2>&1)"
printf '%s\n' "$out" | grep -qE '^  "(pi|opencode|hermes|codex|zed|cursor[^"]*|ymir-skill)",' \
  && bad "--only claude judges the claude section alone" "$out" || ok "--only claude judges the claude section alone"
bash "$ROOT/bin/seat/harness-extensions-install.sh" --check --only nothing >/dev/null 2>&1; [ $? = 2 ] \
  && ok "an unknown section is a usage error" || bad "an unknown section is a usage error"

# ── 2. runtimepin ──
printf 'runtimepin:\n'
cat >"$T/tree/bin/engine/units.sh" <<S
#!/usr/bin/env bash
cat "$T/units.out"; exit 1
S
printf '#!/usr/bin/env bash\ntouch "%s/seated"\n' "$T" >"$T/tree/bin/engine/runtime-seat.sh"
printf '#!/usr/bin/env bash\n[ ! -f "%s/pin.behind" ]\n' "$T" >"$T/tree/bin/engine/pin-refresh.sh"
chmod +x "$T/tree/bin/engine/"*.sh
{ fns runtimepin_unmendable f_runtimepin; echo 's_runtimepin() { return 1; }'; } >"$T/pin_fns.sh"
mend() { rm -f "$T/seated"; SCRIPT_DIR="$T/tree/bin/agents" bash -c '. "$0"; f_runtimepin' "$T/pin_fns.sh"; }
printf '  "x","unit","UNREGISTERED","names a Ymir tree"\n' >"$T/units.out"
mend; [ ! -f "$T/seated" ] && ok "only unregistered: the mend returns without seating" || bad "only unregistered: the mend returns without seating"
touch "$T/pin.behind"; mend; [ -f "$T/seated" ] && ok "a pin behind is still mended" || bad "a pin behind is still mended"
rm -f "$T/pin.behind"
printf '  "x","unit","UNREGISTERED","a"\n  "y","unit","OFF-PIN","b"\n' >"$T/units.out"
mend; [ -f "$T/seated" ] && ok "an off-pin unit is still mended" || bad "an off-pin unit is still mended"

# ── 3. nornir: a seat that does not answer is asked once ──
printf 'nornir:\n'
printf '#!/usr/bin/env bash\necho x >>"%s/ssh.calls"\nexit 255\n' "$T" >"$T/stub/ssh"; chmod +x "$T/stub/ssh"
printf '@heart Mon 09:00 bin/x.sh\n' >"$T/cron.yaml"
printf '{"hosts":{"far-box":{"tailnet":"far.invalid","roles":["heart"]},"other":{"roles":["dev"]}}}\n' >"$T/fleet.json"
for i in 1 2; do
  BROKK_ROLES=dev python3 "$ROOT/bin/time/nornir-status.py" --json --config "$T/cron.yaml" --registry "$T/fleet.json" --state "$T/nstate" >"$T/n.json" 2>/dev/null
done
[ "$(wc -l <"$T/ssh.calls" | tr -d ' ')" = 1 ] && ok "two readings, one ssh to the off machine" || bad "two readings, one ssh to the off machine" "$(wc -l <"$T/ssh.calls")"
grep -q '"status": "DARK"' "$T/n.json" && ok "the off machine still reads DARK from the remembered answer" || bad "still DARK" "$(cat "$T/n.json")"

# a fallback that has not reached its hour is DUE, never red
cat >"$T/due.py" <<'PY'
import contextlib, io, json, runpy, sys, time
ns = runpy.run_path(sys.argv[1])
g = ns["main"].__globals__
def seat(name, spec, me, root, state, ssh):
    now = 1797138000 // 86400 * 86400 + 3600      # 01:00 UTC
    return {"reachable": name != "far-box", "old": False, "running": True, "done_rc": {}, "now": now, "tz": 0, "log": "l",
            "jobs": {"bin/x.sh": (time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(now - 72000)), "", "", "")}}
g["fetch_seat"] = seat
g["self_identity"] = lambda hosts: ("near-box", {"heart"})
sys.argv = ["x", "--json", "--config", sys.argv[2], "--registry", sys.argv[3], "--state", sys.argv[4]]
out = io.StringIO()
with contextlib.redirect_stdout(out):
    ns["main"]()
d = json.loads(out.getvalue())
print(d["jobs"][0]["status"], d["needs"])
PY
printf '@forge 05:30 bin/x.sh\n' >"$T/due.yaml"
printf '{"hosts":{"far-box":{"roles":["forge"]},"near-box":{"roles":["heart"]}}}\n' >"$T/due.json"
out="$(python3 "$T/due.py" "$ROOT/bin/time/nornir-status.py" "$T/due.yaml" "$T/due.json" "$T/dstate" 2>&1)"
[ "$out" = "DUE 0" ] && ok "an off machine whose fallback runs later is DUE, not red" || bad "an off machine whose fallback runs later is DUE, not red" "$out"

# ── 4. pidoor ── (2026-12-14) the door exports YMIR_PI_DOOR=pass into every pi it starts; Eir run from inside
# that pi read the same name as the door's PATH and called it broken ("not the door pass").
printf 'pidoor:\n'
mkdir -p "$HOME/.pi/agent/bin" "$T/pidoor"
printf '#!/usr/bin/env bash\n' >"$HOME/.pi/agent/bin/pi"; chmod +x "$HOME/.pi/agent/bin/pi"
# the block from _pidoor_dst() to f_pidoor() (pidoor_detail carries a one-line `{ …; }` that fns() stops at)
awk 'index($0, "_pidoor_dst()") == 1 { p=1 } index($0, "f_pidoor()") == 1 { exit } p' "$EIR" >"$T/pidoor/fns.sh"
pidoor_run() { env PATH="$HOME/.pi/agent/bin:$PATH" SHELL=/bin/false "$@" bash -c '. "$1"; s_pidoor && echo ok; pidoor_detail' _ "$T/pidoor/fns.sh" 2>&1; }
out="$(pidoor_run YMIR_PI_DOOR=pass)"
case "$out" in ok*"one-home door"*) ok "inside a pi the door started (YMIR_PI_DOOR=pass), pidoor reads ok" ;;
  *) bad "inside a pi the door started (YMIR_PI_DOOR=pass), pidoor reads ok" "$out" ;; esac
out="$(pidoor_run YMIR_PI_DOOR=pass YMIR_PI_DOOR_BIN="$T/pidoor/elsewhere")"
case "$out" in ok*) bad "the path override has its own name (YMIR_PI_DOOR_BIN)" "$out" ;;
  *"not the door $T/pidoor/elsewhere"*) ok "the path override has its own name (YMIR_PI_DOOR_BIN)" ;;
  *) bad "the path override has its own name (YMIR_PI_DOOR_BIN)" "$out" ;; esac

printf 'test_eir_bounds: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
