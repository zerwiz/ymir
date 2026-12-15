#!/usr/bin/env bash
# test_build_budget.sh — the disk is a budget (plan 436): one shared capped target per project, a build that
# refuses under the free-space floor, and a reaper that keeps the cache under its cap.
#
# The guard the plan asks for, in one file:
#   · `build-cache.sh env-pairs` names ONE shared target per project — and two worktrees of one repo share it,
#     so a build never keeps a private target
#   · `build-cache.sh check` refuses under the floor and says why
#   · `bin/agents/build-nice.sh` is the build door: it refuses at the floor WITHOUT running the command, and it
#     hands a real build the shared target
#   · a fake build writes 3x the cap; the reaper drops the least recently used until the cache is under the cap,
#     never a target touched inside `min_age_min`, never one a live process stands in, and a --dry-run keeps all
#   · the cap, the floor and the legacy globs are read from config/builds.yaml (in a temp home, never the real one)
#
# Fenced: everything happens under a temp home and a temp cache; the legacy roots are pointed at a temp dir so
# the test can never reap the machine's real ~/.cache.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
BC="$ROOT/bin/engine/build-cache.sh"
BN="$ROOT/bin/agents/build-nice.sh"
REAP="$ROOT/bin/engine/build-cache-reap.sh"
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; [ -n "${2-}" ] && printf '      %s\n' "$2"; fail=1; }

[ -x "$BC" ] || { bad "bin/engine/build-cache.sh exists and is executable"; exit 1; }
[ -x "$BN" ] || { bad "bin/agents/build-nice.sh exists and is executable"; exit 1; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export YMIR_HOME="$T/home"
export YMIR_BUILD_CACHE="$T/cache"
export YMIR_BUILD_PROJECT="proj-$$"
export YMIR_BUILD_FLOOR_GB=0
export YMIR_BUILD_MIN_AGE_MIN=30
mkdir -p "$YMIR_HOME/config" "$YMIR_BUILD_CACHE" "$T/legacy"
# a temp config: the SAME shape as the tracked one, with the legacy globs pointed at a temp dir
cat >"$YMIR_HOME/config/builds.yaml" <<EOF
cache_root: $YMIR_BUILD_CACHE
cap_gb: 40
floor_gb: 25
min_age_min: 30
legacy_roots: $T/legacy
legacy_globs: "*-target cargo-target-*"
tmp_max_gb: 32
EOF

# ── one shared target per project ─────────────────────────────────────────────
want="$YMIR_BUILD_CACHE/$YMIR_BUILD_PROJECT"
got="$("$BC" target)"
[ "$got" = "$want" ] && ok "the target is \$YMIR_BUILD_CACHE/<project>: $got" || bad "target" "$got != $want"
"$BC" env-pairs | grep -qx "CARGO_TARGET_DIR=$want" && ok "env-pairs exports the shared CARGO_TARGET_DIR" || bad "env-pairs: $("$BC" env-pairs)"
eval "$("$BC" env | tr '\n' ';')" 2>/dev/null; [ "${CARGO_TARGET_DIR:-}" = "$want" ] && ok "env is evalable and sets CARGO_TARGET_DIR" || bad "env did not set CARGO_TARGET_DIR"

# two worktrees of ONE repo share one target: the project is the main clone, never the worktree (the per-errand shape that filled the disk)
R="$T/repo"; mkdir -p "$R"; ( cd "$R" && git init -q . && git -c user.email=t@example.invalid -c user.name=t commit -q --allow-empty -m x ) >/dev/null 2>&1
git -C "$R" worktree add -q "$T/wt" -b wt-branch >/dev/null 2>&1
a="$( cd "$R" && env -u YMIR_BUILD_PROJECT "$BC" target )"
b="$( cd "$T/wt" && env -u YMIR_BUILD_PROJECT "$BC" target )"
{ [ -n "$a" ] && [ "$a" = "$b" ] && case "$a" in */repo) true ;; *) false ;; esac; } \
  && ok "the main clone and its worktree share ONE target ($a)" || bad "worktrees got different targets" "$R -> $a ; wt -> $b"

# ── the floor: a build refuses before it starts ───────────────────────────────
out="$(YMIR_BUILD_FLOOR_GB=999999 "$BC" check 2>&1)"; rc=$?
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q refused; } && ok "check refuses under the floor and says so" || bad "check at the floor rc=$rc" "$out"
out="$(YMIR_BUILD_FLOOR_GB=999999 "$BC" check --quiet 2>&1)"; rc=$?
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'REFUSED'; } && ok "check --quiet refuses on stderr (the build door's shape)" || bad "check --quiet rc=$rc" "$out"
"$BC" check >/dev/null 2>&1 && ok "check passes with free space above the floor" || bad "check refused with free space"

rm -f "$T/ran"
out="$(YMIR_BUILD_FLOOR_GB=999999 YMIR_BUILD_NICE_ROAD=nice "$BN" -- sh -c "touch '$T/ran'" 2>&1)"; rc=$?
{ [ "$rc" = 3 ] && [ ! -e "$T/ran" ]; } && ok "the build door refuses at the floor and runs nothing (exit 3)" || bad "build-nice ran the command under the floor rc=$rc" "$out"
printf '%s' "$out" | grep -q 'REFUSED' && ok "the door names the refusal in words" || bad "the refusal is silent" "$out"
out="$(YMIR_BUILD_NICE_ROAD=nice "$BN" -- sh -c 'printf "%s" "$CARGO_TARGET_DIR"')" 2>&1
[ "$out" = "$want" ] && ok "a build that may start is handed the shared target ($out)" || bad "the door did not pass the shared target" "$out"

# ── the reaper: a fake build writes 3x the cap, and the cache lands under it ──
mk() {  # <name> <mb> <age-hours>
  local d="$YMIR_BUILD_CACHE/$1"
  mkdir -p "$d"; head -c "$(( $2 * 1024 * 1024 ))" /dev/zero >"$d/blob" 2>/dev/null
  touch -d "-$3 hours" "$d" "$d/blob"
  return 0
}
rm -rf "$YMIR_BUILD_CACHE"/*; mkdir -p "$YMIR_BUILD_CACHE"
mk oldest 2 3
mk middle 2 2
mk newest 2 1
mk fresh  2 0            # youngest of all: under the freshness guard it is never a candidate
mkdir -p "$T/legacy/cargo-target-old"; head -c $(( 2 * 1024 * 1024 )) /dev/zero >"$T/legacy/cargo-target-old/blob"
touch -d '-4 hours' "$T/legacy/cargo-target-old" "$T/legacy/cargo-target-old/blob"
cap="0.003"   # ~3 MB: three 2 MB targets is twice the cap

out="$("$BC" reap --cap "$cap" --dry-run 2>&1)"; rc=$?
{ [ "$rc" = 0 ] && [ -e "$YMIR_BUILD_CACHE/oldest" ]; } && ok "a dry run removes nothing" || bad "dry run removed a target" "$out"

out="$("$BC" reap --cap "$cap" 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "the reaper runs clean" || bad "reaper rc=$rc" "$out"
total_kb="$(du -sk "$YMIR_BUILD_CACHE"/* "$T/legacy"/* 2>/dev/null | awk '{s+=$1} END{print s+0}')"
cap_kb="$(awk -v g="$cap" 'BEGIN{printf "%d", g*1048576}')"
[ "$total_kb" -le "$cap_kb" ] && ok "after the reap the cache is under the cap ($((total_kb/1024)) MB <= $((cap_kb/1024)) MB)" || bad "the cache is still over its cap" "$((total_kb/1024)) MB > $((cap_kb/1024)) MB"
[ ! -e "$YMIR_BUILD_CACHE/oldest" ] && [ ! -e "$T/legacy/cargo-target-old" ] && ok "the least recently used go first — a shared target and a legacy per-worktree one" || bad "the wrong targets went" "$(ls "$YMIR_BUILD_CACHE" "$T/legacy" 2>&1)"
[ -e "$YMIR_BUILD_CACHE/fresh" ] && ok "a target touched inside min_age_min is never reaped (a build may be running)" || bad "a fresh target was reaped"

# a target a live process stands in is held, whatever its age
mkdir -p "$YMIR_BUILD_CACHE/held"; head -c $(( 4 * 1024 * 1024 )) /dev/zero >"$YMIR_BUILD_CACHE/held/blob"
touch -d '-9 hours' "$YMIR_BUILD_CACHE/held" "$YMIR_BUILD_CACHE/held/blob"
( cd "$YMIR_BUILD_CACHE/held" && sleep 3 ) &
hpid=$!
sleep 1
"$BC" reap --cap 0.001 >/dev/null 2>&1
[ -e "$YMIR_BUILD_CACHE/held/blob" ] && ok "a target a live process stands in is never reaped" || bad "a held target was reaped"
wait "$hpid" 2>/dev/null || true

# ── the numbers come from config/builds.yaml, and the row is parseable ───────
"$BC" limits | grep -q "\"cap_gb\",\"40\"" && ok "the cap is read from config/builds.yaml" || bad "config cap: $("$BC" limits)"
out="$("$REAP" 2>&1)"; rc=$?
{ [ "$rc" = 0 ] && [ -z "$out" ]; } && ok "the schedule row is silent on a healthy disk" || bad "row on a healthy disk rc=$rc" "$out"
mkdir -p "$YMIR_BUILD_CACHE/rowtest"; head -c $(( 4 * 1024 * 1024 )) /dev/zero >"$YMIR_BUILD_CACHE/rowtest/blob"
touch -d '-9 hours' "$YMIR_BUILD_CACHE/rowtest" "$YMIR_BUILD_CACHE/rowtest/blob"
out="$(YMIR_BUILD_CACHE_CAP_GB=0.001 "$REAP" 2>&1)"; rc=$?
row="$(printf '%s\n' "$out" | sed -n 2p)"
{ [ "$rc" = 0 ] && [ "$(printf '%s' "$row" | cut -d, -f2 | tr -d '"')" = "0.001" ] && [ ! -e "$YMIR_BUILD_CACHE/rowtest" ]; } \
  && ok "the schedule row reaps against its cap and reports it" || bad "row: rc=$rc $out"
out="$(YMIR_BUILD_FLOOR_GB=999999 "$REAP" 2>&1)"; rc=$?
{ [ "$rc" = 3 ] && grep -q "build cache is under its disk floor" "$YMIR_HOME/state/.wake-queue" 2>/dev/null; } \
  && ok "under the floor the row wakes the helm once (exit 3)" || bad "the row did not wake the helm" "rc=$rc $out $(cat "$YMIR_HOME/state/.wake-queue" 2>&1)"

[ "$fail" = 0 ] && printf 'PASS  test_build_budget\n' || printf 'FAIL  test_build_budget\n'
exit "$fail"
