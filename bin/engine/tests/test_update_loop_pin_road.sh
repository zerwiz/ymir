#!/usr/bin/env bash
# test_update_loop_pin_road.sh — the update loop moves the pin that every unit runs from (2026-12-12).
#
# WHY. On the heart the loop staged with `release-build.sh` and flipped with `release-flip.sh`, which
# move `~/ymir-current`. Nothing runs from that link: every unit runs from the pin `~/ymir-runtime`,
# a link to `release.sh`'s `releases/current`. Main `534588e7` was proven, its flip moved nothing,
# and the pin was moved by hand.
#
# WHAT THIS PROVES, with stubbed doors that log each call:
#   1. a pin-road seat stages with `release.sh build --ref <sha>` and flips with `release.sh flip <sha>`,
#      and never calls `release-build.sh` or `release-flip.sh`; the pin then names the candidate
#   2. a flip whose witness refuses (a service refused its restart) rolls back through `release.sh rollback`
#   3. while the desk is held (in-call.sh holder prints a name) no flip and no restart happen: the loop holds
#   4. `rollback` on a pin-road seat goes through `release.sh`
#   5. an old-road seat (no pin link) is unchanged: release-build.sh and release-flip.sh, never release.sh
set -uo pipefail
export YMIR_GOVERNOR=off   # the machine's strain is the governor's own test (bin/fleet/tests/test_room_governor.sh)
REPO_ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
pass=0; fail=0
t() { local name=$1; shift; if "$@"; then printf '  ok   %s\n' "$name"; pass=$((pass+1)); else printf '  FAIL %s\n' "$name"; fail=$((fail+1)); fi; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/tmp"; export TMPDIR="$T/tmp"
# every path the loop or a door could touch is fenced into $T: the seat's real pin, releases and home stay out
export HOME="$T/home" YMIR_HOME="$T/ymirhome" YMIR_RELEASES_DIR="$T/old-releases" YMIR_CURRENT_LINK="$T/old-current" \
       YMIR_SHARED_DIR="$T/shared" YMIR_PROOFS_DIR="$T/proofs" XDG_STATE_HOME="$T/state" XDG_DATA_HOME="$T/data" \
       YMIR_HEAVY_SLOT="$T/state/heavy-slot.lock" YMIR_HEAVY_SLOT_HELD=0 \
       YMIR_RUNTIME_DIR="$T/runtime" YMIR_RELEASES="$T/pinrel" CALLS="$T/calls" DESK="$T/desk"
mkdir -p "$HOME" "$YMIR_HOME/config"

R="$T/repo"; mkdir -p "$R/bin/engine" "$R/bin/gates" "$R/bin/desk"
( cd "$R" && git init -q . && git config user.email t@example.invalid && git config user.name test \
  && echo fixture >README.md && git add README.md && git commit -qm fixture \
  && git update-ref refs/remotes/origin/main HEAD ) >/dev/null 2>&1
SHA="$(git -C "$R" rev-parse HEAD)"; ID="${SHA:0:12}"; OLD="aaaaaaaaaaaa"

# the REAL doors under test
cp "$REPO_ROOT/bin/engine/update-loop.sh" "$REPO_ROOT/bin/engine/release-lib.sh" "$R/bin/engine/"
mkdir -p "$R/bin/vault" "$R/bin/pi"
cp "$REPO_ROOT/bin/vault/"{state-link,hoard-lib}.sh "$R/bin/vault/"
cp "$REPO_ROOT/bin/pi/arm-pin-lib.sh" "$R/bin/pi/"
cp "$REPO_ROOT/bin/heavy-slot.sh" "$R/bin/heavy-slot.sh"
LOOP="$R/bin/engine/update-loop.sh"

# the stubs: each logs its call; release.sh moves the pin's `current` as the real one does
cat >"$R/bin/engine/release.sh" <<'STUB'
#!/usr/bin/env bash
echo "release.sh $* restart=${YMIR_RELEASE_RESTART:-on}" >>"$CALLS"
B="$YMIR_RELEASES"
case "$1" in
  build) sha="${3:0:12}"; mkdir -p "$B/releases/$sha"; : >"$B/releases/$sha/.release-proved"; echo "release	$B/releases/$sha	built and proved" ;;
  flip)  readlink -f "$B/current" >"$B/previous"; ln -sfn "$B/releases/$2" "$B/current"; echo "current	$B/releases/$2"
         [ "${STUB_RESTART_FAIL:-0}" = 1 ] && echo '  "ymir-gate.service","FAIL","systemctl refused the restart"'
         [ "${STUB_FLIP_EXIT:-0}" = 0 ] || exit "$STUB_FLIP_EXIT" ;;
  rollback) p="$(cat "$B/previous")"; ln -sfn "$p" "$B/current"; echo "current	$p" ;;
esac
exit 0
STUB
for s in release-build release-flip release-health; do
  printf '#!/usr/bin/env bash\necho "%s.sh $*" >>"$CALLS"\n' "$s" >"$R/bin/engine/$s.sh"
done
# the old road's flip moves the old link, so the old-road seat sees itself up to date afterwards
printf 'ln -sfn "$YMIR_RELEASES_DIR/$1" "$YMIR_CURRENT_LINK"; mkdir -p "$YMIR_RELEASES_DIR/$1"\n' >>"$R/bin/engine/release-flip.sh"
printf '#!/usr/bin/env bash\ncat "$DESK" 2>/dev/null\n' >"$R/bin/desk/in-call.sh"
chmod +x "$R"/bin/engine/*.sh "$R/bin/heavy-slot.sh" "$R/bin/desk/in-call.sh"
# a proof from elsewhere, so the loop goes straight to the flip
"$LOOP" proof-record "$ID" --result pass --source test >/dev/null 2>&1

pin_seat() {  # a fresh pin-road seat running $OLD
  rm -rf "$YMIR_RELEASES" "$YMIR_RUNTIME_DIR"; : >"$CALLS"; : >"$DESK"
  mkdir -p "$YMIR_RELEASES/releases/$OLD"; : >"$YMIR_RELEASES/releases/$OLD/.release-proved"
  ln -sfn "$YMIR_RELEASES/releases/$OLD" "$YMIR_RELEASES/current"
  ln -sfn "$YMIR_RELEASES/current" "$YMIR_RUNTIME_DIR"
}
pin_names() { [ "$(basename "$(readlink -f "$YMIR_RUNTIME_DIR")")" = "$1" ]; }
called()    { grep -q -- "$1" "$CALLS"; }
never()     { ! grep -q -- "$1" "$CALLS"; }

# ── 1. a pin-road seat moves the pin through release.sh ─────────────────────
pin_seat
"$LOOP" run >"$T/p1.out" 2>&1; rc1=$?
t "the pin-road pass names its road"                              grep -q '^ROAD,pin,' "$T/p1.out"
t "it stages with release.sh build --ref <main sha>"              called "^release.sh build --ref $SHA"
t "it flips with release.sh flip <sha>, restarting services"      called "^release.sh flip $ID restart=on"
t "it never calls release-build.sh"                               never '^release-build.sh'
t "it never calls release-flip.sh"                                never '^release-flip.sh'
t "the pin now names the candidate"                               pin_names "$ID"
t "the pass ends WITNESS,ok and exits 0"                          bash -c 'grep -q "^WITNESS,ok" "$1" && [ "$2" = 0 ]' _ "$T/p1.out" "$rc1"
"$LOOP" run >"$T/p1b.out" 2>&1
t "the next pass sees the pin up to date"                         grep -q "^LOOK,up to date,$ID" "$T/p1b.out"

# ── 2. a refused flip rolls back through the same road ──────────────────────
pin_seat
STUB_RESTART_FAIL=1 "$LOOP" run >"$T/p2.out" 2>&1; rc2=$?
t "a refused restart fails the witness (exit 1)"                  bash -c 'grep -q "^WITNESS,FAIL,a service refused" "$1" && [ "$2" = 1 ]' _ "$T/p2.out" "$rc2"
t "it rolls back with release.sh rollback"                        called '^release.sh rollback'
t "it never rolls back with release-flip.sh"                      never '^release-flip.sh'
t "the pin names the old release again"                           pin_names "$OLD"
pin_seat
STUB_FLIP_EXIT=1 "$LOOP" run >"$T/p2b.out" 2>&1
t "a flip that moved the pin and then failed is rolled back"      bash -c 'grep -q "^FLIP,FAIL,1 — the pin had moved" "$1"' _ "$T/p2b.out"
t "... through release.sh, back to the old release"               bash -c 'grep -q "^release.sh rollback" "$1" && [ "$(basename "$(readlink -f "$2")")" = "$3" ]' _ "$CALLS" "$YMIR_RUNTIME_DIR" "$OLD"

# ── 3. the desk: no flip, no restart while a call holds it ──────────────────
pin_seat; echo "Discord" >"$DESK"
"$LOOP" run >"$T/p3.out" 2>&1; rc3=$?
t "the loop holds with a line naming the desk (exit 4)"           bash -c 'grep -q "^HOLD,desk in a call,.*Discord" "$1" && [ "$2" = 4 ]' _ "$T/p3.out" "$rc3"
t "no flip was called while the desk is held"                     never '^release.sh flip'
t "the pin did not move"                                          pin_names "$OLD"

# ── 4. the rollback verb on a pin-road seat ─────────────────────────────────
pin_seat; "$LOOP" run >/dev/null 2>&1; : >"$CALLS"
"$LOOP" rollback >"$T/p4.out" 2>&1
t "rollback goes through release.sh rollback"                     called '^release.sh rollback restart=on'
t "rollback never calls release-flip.sh"                          never '^release-flip.sh'
: >"$CALLS"; echo "Meet" >"$DESK"
"$LOOP" rollback --to "$ID" >"$T/p4b.out" 2>&1
t "rollback --to while the desk is held moves the pin with no restart" called "^release.sh flip $ID restart=off"

# ── 5. an old-road seat is unchanged ───────────────────────────────────────
rm -rf "$YMIR_RELEASES" "$YMIR_RUNTIME_DIR" "$YMIR_CURRENT_LINK" "$YMIR_RELEASES_DIR"; : >"$CALLS"; : >"$DESK"
"$LOOP" run >"$T/p5.out" 2>&1; rc5=$?
t "a seat with no pin link takes the old road"                    grep -q '^ROAD,current,' "$T/p5.out"
t "it stages with release-build.sh"                               called "^release-build.sh $SHA"
t "it flips with release-flip.sh"                                 called "^release-flip.sh $ID"
t "it never calls release.sh"                                     never '^release.sh '
t "the old-road pass exits 0"                                     [ "$rc5" -eq 0 ]

printf 'update-loop pin road: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
