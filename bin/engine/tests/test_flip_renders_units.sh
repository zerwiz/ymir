#!/usr/bin/env bash
# test_flip_renders_units.sh — a pin move re-renders the units (plan 417 §3.11).
#
# WHY. heimdall's pin moved to a release that carried new unit definitions, but no road wrote them: five units
# stayed on the old text and stayed `failed` (2026-12-13). The update loop's pin road calls only `release.sh flip`,
# so the flip is the one place every seat passes.
#
# WHAT THIS PROVES: a flip of the pin runs the NEW release's `units.sh write --no-restart`, before the restart;
# `--no-restart` flips still write; a flip that does not move the running pin writes nothing; a failing write is
# said and does not undo the flip; YMIR_RELEASE_UNITS=off holds it.
set -uo pipefail
ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
pass=0; fail=0
t() { local name=$1; shift; if "$@"; then printf '  ok   %s\n' "$name"; pass=$((pass+1)); else printf '  FAIL %s\n' "$name"; fail=$((fail+1)); fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_DATA_HOME="$T/data" XDG_STATE_HOME="$T/state" YMIR_RELEASES="$T/rel" \
       YMIR_RUNTIME_DIR="$T/pin" CALLS="$T/calls" YMIR_HOME="$T/ymirhome"
mkdir -p "$HOME" "$YMIR_HOME"

release() {  # <sha> [units-exit]
  local d="$T/rel/releases/$1"
  mkdir -p "$d/bin/engine"; : >"$d/.release-proved"
  printf '#!/usr/bin/env bash\necho "units %s $* pin=$(readlink -f "$YMIR_RUNTIME_DIR" | sed "s,.*/,,")" >>"$CALLS"\nexit %s\n' "$1" "${2:-0}" >"$d/bin/engine/units.sh"
  printf '#!/usr/bin/env bash\necho "restart %s" >>"$CALLS"\n' "$1" >"$d/bin/engine/release-services.sh"
  chmod +x "$d"/bin/engine/*.sh
}
release aaaa; release bbbb; release cccc 1
ln -sfn "$T/rel/releases/aaaa" "$T/rel/current"; ln -sfn "$T/rel/current" "$T/pin"
flip() { bash "$ROOT/bin/engine/release.sh" flip "$@" 2>&1; }

: >"$CALLS"; flip bbbb >/dev/null
t "a flip writes the units from the NEW release, without restarting" grep -qx 'units bbbb write --no-restart pin=bbbb' "$CALLS"
t "and before the services restart" test "$(grep -n . "$CALLS" | grep -m1 ':units' | cut -d: -f1)" -lt "$(grep -n . "$CALLS" | grep -m1 ':restart' | cut -d: -f1)"
: >"$CALLS"; flip aaaa --no-restart >/dev/null
t "a --no-restart flip still writes them" grep -qx 'units aaaa write --no-restart pin=aaaa' "$CALLS"
: >"$CALLS"; out="$(flip cccc)"
t "a failing write is said" grep -q 'units.*FAILED' <<<"$out"
t "and the flip stands" test "$(readlink -f "$T/rel/current")" = "$T/rel/releases/cccc"
: >"$CALLS"; YMIR_RELEASE_UNITS=off flip bbbb >/dev/null
t "YMIR_RELEASE_UNITS=off holds it" test -z "$(grep '^units' "$CALLS")"
mkdir -p "$T/elsewhere"; ln -sfn "$T/elsewhere" "$T/pin"
: >"$CALLS"; flip aaaa >/dev/null
t "a flip that does not move this pin writes nothing" test -z "$(grep '^units' "$CALLS")"
printf '%s ok, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
