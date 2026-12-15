#!/usr/bin/env bash
# test_runtime_candidate.sh — plan 434: the candidate marker, with a fake origin, fake machines and no real unit.
#   1. without a marker the pin follows main; with one it stays on the candidate (runtime-deploy, pin-refresh, seat)
#   2. a marker whose branch is gone → main, and the stale marker is named and paged
#   3. the merge clears the marker and the interim environment.d line, and tells the other machines
#   4. a marker older than 7 days pages; armpin's lib, python and Saga's line read the same answer
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1: $2" ;; esac; }
unset YMIR_RUNTIME_BRANCH YMIR_STATE_DIR YMIR_RUNTIME_UNITS 2>/dev/null || true

mkdir -p "$T/bin" "$T/home/state" "$T/home/config/environment.d" "$T/home/hodd/data"
cat > "$T/bin/systemctl" <<'S'
#!/usr/bin/env bash
case "$*" in *show-environment*) : ;; *list-unit-files*) printf 'fake.service\n' ;;
  *ActiveState*) printf 'active\nrunning\n' ;; *"-p Type"*) printf 'simple\n' ;; *"-p Result"*) printf 'success\n' ;; esac
exit 0
S
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "%s"\n' "$T/paged" > "$T/bin/notify"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "%s"\n' "$T/told" > "$T/bin/arm-send"
chmod +x "$T/bin/"*
printf '{"hosts":{"other-a":{},"other-b":{}}}\n' > "$T/home/hodd/data/fleet.json"

g() { git -C "$T/origin" -c user.email=t@t -c user.name=t "$@"; }
git init -q -b main "$T/origin"
mkdir -p "$T/origin/bin/engine"; printf '#!/usr/bin/env bash\nexit 0\n' > "$T/origin/bin/engine/units.sh"
chmod +x "$T/origin/bin/engine/units.sh"
g add -A; g commit -qm one
g checkout -qb cand; printf 'c\n' > "$T/origin/c.txt"; g add -A; g commit -qm cand; cand=$(g rev-parse HEAD)
g checkout -q main
git clone -q "$T/origin" "$T/pin"

envs() { env HOME="$T/home" YMIR_HOME="$T/home" XDG_CONFIG_HOME="$T/home/config" PATH="$T/bin:$PATH" \
  YMIR_RUNTIME_DIR="$T/pin" YMIR_RUNTIME_UNITS=fake YMIR_RUNTIME_SETTLE_MIN=0 YMIR_RUNTIME_POLL_SECONDS=0 \
  YMIR_CANDIDATE_NOTIFY="$T/bin/notify" YMIR_CANDIDATE_ARM_SEND="$T/bin/arm-send" "$@" 2>&1; }
cand_door() { envs bash "$REPO/bin/engine/runtime-candidate.sh" "$@"; }
deploy() { envs bash "$REPO/bin/engine/runtime-deploy.sh" "$@"; }
pincheck() { envs bash "$REPO/bin/engine/pin-refresh.sh" --check; }
at() { git -C "$T/pin" rev-parse HEAD; }
mark="$T/home/state/runtime-candidate"

deploy >/dev/null; [ "$(at)" = "$(g rev-parse main)" ] && ok "without a marker the pin follows main" || bad "no marker: not on main"
out=$(cand_door enrol nothere); has "a branch origin lacks is refused" "$out" "no branch"
[ ! -e "$mark" ] && ok "a refused enrol writes nothing" || bad "marker written"
cand_door enrol cand --plan 434 --by tester >/dev/null
grep -qx "head=$cand" "$mark" && grep -qx 'plan=434' "$mark" && ok "enrol writes branch, head, who, when and plan" || bad "marker: $(cat "$mark")"
out=$(deploy); rc=$?
[ "$rc" = 0 ] && [ "$(at)" = "$cand" ] && ok "with a marker Gróa moves to the candidate" || bad "candidate deploy rc=$rc $out"
has "the report names the branch" "$out" "on the candidate cand for plan 434"
deploy >/dev/null; [ "$(at)" = "$cand" ] && ok "a second Gróa run stays put" || bad "second run moved"
out=$(pincheck); rc=$?
[ "$rc" = 0 ] && ok "the pin on the marked candidate reads current" || bad "pin-refresh rc=$rc $out"
has "it says which candidate" "$out" "on the candidate cand for plan 434"
mv "$mark" "$mark.aside"
pincheck >/dev/null; [ $? != 0 ] && ok "without the marker the same pin is the old red reading" || bad "no marker read green"
mv "$mark.aside" "$mark"
envs bash "$REPO/bin/engine/runtime-seat.sh" >/dev/null
[ "$(at)" = "$cand" ] && grep -qx 'YMIR_RUNTIME_BRANCH="main"' "$T/home/config/runtime.env" \
  && ok "the seat keeps the candidate and records main, never the candidate" || bad "seat: $(cat "$T/home/config/runtime.env")"
rm -f "$T/home/config/runtime.env"
has "Saga's line names it" "$(cand_door head)" "on candidate cand since "
b=$(envs bash -c '. "$1/bin/pi/arm-pin-lib.sh"; arm_pin_branch v; echo "$v"' _ "$REPO"); [ "$b" = cand ] && ok "the arm's lib reads the marker" || bad "arm lib: $b"
b=$(envs env PYTHONPATH="$REPO/src" python3 -c 'from ymir_runtime.paths import runtime_pin_branch as r; print(r())')
[ "$b" = cand ] && ok "python reads the marker" || bad "python: $b"

printf 'YMIR_RUNTIME_BRANCH="main"\n' >"$T/home/config/runtime.env"
out=$(envs bash "$REPO/bin/gates/guards/runtime-pinned-guard.sh" check); rc=$?
[ "$rc" = 0 ] && ok "the pinned-runtime ward takes the candidate" || bad "ward rc=$rc $out"
rm -f "$T/home/config/runtime.env"

# 4 · old
sed -i 's/^at=.*/at=2000-01-01T00:00:00Z/' "$mark"
out=$(cand_door check); rc=$?
[ "$rc" = 1 ] && grep -q 'runtime-candidate.sh clear' "$T/paged" && ok "a week-old marker pages with the command" || bad "old: rc=$rc $out"

# 2 · gone, not merged
g branch -qm cand kept; : > "$T/paged"
out=$(deploy); [ "$(at)" = "$(g rev-parse main)" ] && ok "a gone branch follows main" || bad "gone: $out"
has "the stale marker is reported" "$out" "gone from origin"
grep -q 'gone from origin' "$T/paged" && ok "and paged" || bad "gone not paged"
grep -q '^gone=' "$mark" && ok "the marker is kept, marked gone" || bad "marker lost"
g branch -qm kept cand; deploy >/dev/null
[ "$(at)" = "$cand" ] && ! grep -q '^gone=' "$mark" && ok "a branch that comes back is followed again" || bad "did not recover"

# 3 · merged: found by Gróa
printf 'YMIR_RUNTIME_BRANCH=cand\nOTHER=1\n' > "$T/home/config/environment.d/ymir.conf"
g merge -q --no-ff -m land cand
out=$(YMIR_RUNTIME_BRANCH=cand deploy)
[ ! -e "$mark" ] && [ "$(at)" = "$(g rev-parse main)" ] && ok "after the merge Gróa clears the marker and follows main" || bad "merged: $out"
[ "$(cat "$T/home/config/environment.d/ymir.conf")" = "OTHER=1" ] && ok "the interim environment line is removed, only it" || bad "env.d"
YMIR_RUNTIME_BRANCH=cand deploy >/dev/null; [ "$(at)" = "$(g rev-parse main)" ] \
  && ok "a process still carrying the old variable is not led back" || bad "stale env followed"

# 3 · merged: the merge door
g checkout -qb cand2; printf 'd\n' > "$T/origin/d.txt"; g add -A; g commit -qm c2; g checkout -q main
cand_door enrol cand2 >/dev/null; : > "$T/told"
cand_door landed someone-elses-branch >/dev/null
[ -e "$mark" ] && [ ! -s "$T/told" ] && ok "another branch landing changes nothing" || bad "other branch cleared it"
cand_door landed cand2 >/dev/null
[ ! -e "$mark" ] && [ "$(grep -c 'clear --branch cand2' "$T/told")" = 2 ] && ok "the merge door clears it and tells each machine the command" || bad "landed: $(cat "$T/told")"

printf '%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
