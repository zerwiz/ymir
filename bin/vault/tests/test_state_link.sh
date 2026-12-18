#!/usr/bin/env bash
# Exercise real startup, update and release entry points in a disposable home.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
t="$(mktemp -d)"
trap 'rm -rf -- "$t"' EXIT
export HOME="$t/user" YMIR_HOME="$t/operator home" YMIR_CONFIG_DIR="$t/config"
export YMIR_RUNTIME_DIR="$t/runtime" YMIR_RELEASES="$t/releases" YMIR_ALLOW_WORKTREE_RUNTIME=1
export YMIR_SHARED_DIR="$t/shared" YMIR_RELEASES_DIR="$t/versions" YMIR_CURRENT_LINK="$t/current"
export GIT_CONFIG_GLOBAL=/dev/null PYTHONDONTWRITEBYTECODE=1
unset YMIR_STATE_DIR YMIR_HOARD_LIB_LOADED YMIR_STYLE_LOADED YMIR_GROA_PIN BROKK_ROOT_OVERRIDE BROKK_HOME
unset BROKK_RUNES_LOCK BROKK_RUNES_DIR BROKK_RUNES_FILE _GLEIPNIR_LOADED
tree="$t/source"
pin="$YMIR_RUNTIME_DIR"
state="$YMIR_HOME/state"
guard="$tree/bin/vault/state-link.sh"
mkdir -p "$HOME" "$pin" "$YMIR_HOME/config" "$YMIR_CONFIG_DIR" "$tree"/{.pi,RULES,scripts,bin/{vault,desktop,pi,time,agents,skuld}}
cp "$root/bin/vault/"{state-link,hoard-lib}.sh "$tree/bin/vault/"
cp "$root/bin/pi/arm-pin-lib.sh" "$tree/bin/pi/"
cp "$root/bin/skuld/realm-lib.sh" "$tree/bin/skuld/"
cp "$root/bin/time/"{saga-session-start,saga-head-lib}.sh "$tree/bin/time/"
cp "$root/scripts/start.sh" "$tree/scripts/"
cp "$root/bin/agents/groa-update.sh" "$tree/bin/agents/"
cd "$tree"
# Stop the isolated launch at the first dependency after the guard, before services or locks.
printf 'echo reached-start\nexit 0\n' >bin/desktop/ymir-style.sh
printf 'echo reached-session\nexit 0\n' >bin/vault/gleipnir-lock-lib.sh
refuse() {
  if "$@" >"$t/out" 2>&1 || ! grep -q 'state-link:' "$t/out"; then
    cat "$t/out" >&2
    printf 'expected a state conflict from %s\n' "$*" >&2
    exit 1
  fi
}
refuse bash "$guard" --check --pin "$tree"
bash scripts/start.sh --root >/dev/null
[ ! -e "$state" ] && [ ! -e "$tree/state" ] && [ ! -e "$pin/state" ] || exit 1

# Reproduce the original first write, before a checkout has its link.
PYTHONPATH="$root/src" BROKK_HOME="$pin" BROKK_STATE_OVERRIDE="$t/worker" python3 - <<'PY'
import os
from pathlib import Path
from ymir_runtime.state import runes

runes.append("test", "first", "before startup")
assert runes.lock_path().samefile(Path(os.environ["YMIR_HOME"]) / "state/runes.lock")
assert runes.lock_path(dict(os.environ, YMIR_STATE_DIR="/override")) == Path("/override/runes.lock")
assert runes.lock_path(dict(os.environ, BROKK_RUNES_LOCK="/other")) == Path("/other")
PY
[ ! -e "$pin/state" ]
ln "$state/runes.lock" "$t/lock"
printf 'history\000\377\n' >"$state/record"
cp "$state/record" "$t/original"
ln -s record "$state/alias"
[ "$(bash scripts/start.sh)" = reached-start ]
bash "$guard" --check --pin "$tree"
[ "$tree/state/runes.lock" -ef "$t/lock" ] && [ "$pin/state/runes.lock" -ef "$t/lock" ] || exit 1
unlink "$pin/state"
bash bin/time/saga-session-start.sh | grep -q reached-session
bash "$guard" --check --pin "$tree"
echo 'ok first append, app startup and session startup share one lock'

printf '%s\r\n' "$YMIR_HOME" >"$YMIR_CONFIG_DIR/home"
printf 'YMIR_RUNTIME_DIR="%s"\n' "$pin" >"$YMIR_HOME/config/runtime.env"
unlink "$pin/state"
env -u YMIR_HOME -u YMIR_RUNTIME_DIR bash "$guard" --pin "$tree"
[ "$pin/state" -ef "$state" ]
mkdir "$t/relative" "$t/parallel"
ln -s '../operator home/state' "$t/relative/state"
bash "$guard" "$t/relative"
[ "$(readlink "$t/relative/state")" = '../operator home/state' ]
pids=()
for i in {1..12}; do
  YMIR_STATE_DIR="$t/override" bash "$guard" "$t/parallel" &
  pids+=("$!")
done
for pid in "${pids[@]}"; do wait "$pid"; done
[ "$t/parallel/state" -ef "$t/override" ]
echo 'ok recorded paths, relative link and 12 concurrent starts with an override'

mkdir -p "$t/wrong/ymirhome/state" "$t/unlinked"
printf 'different' >"$t/wrong/ymirhome/state/record"
unlink "$pin/state"
ln -s "$t/wrong/ymirhome/state" "$pin/state"
refuse bash "$guard" --pin "$t/unlinked"
[ ! -e "$t/unlinked/state" ]
refuse bash scripts/start.sh
refuse bash bin/time/saga-session-start.sh
refuse bash bin/agents/groa-update.sh
[ "$(cat "$pin/state/record")" = different ]
# The desktop launcher's --root probe is read-only. A real launch must stop
# before dependency installation, process detection or window creation.
mkdir -p apps/hlidskjalf/src
cp "$root/scripts/electron.sh" scripts/
cp "$root/bin/desktop/"{app-lib,ymir-style}.sh bin/desktop/
export YMIR_ROOT_DIR="$tree"
[ "$(bash scripts/electron.sh --root)" = "$tree" ]
refuse bash scripts/electron.sh start --no-install
unset YMIR_ROOT_DIR
unlink "$pin/state"
ln -s "$t/dangling" "$pin/state"
refuse bash "$guard" "$pin"
[ "$(readlink "$pin/state")" = "$t/dangling" ]
unlink "$pin/state"
printf 'file' >"$pin/state"
refuse bash "$guard" "$pin"
[ "$(cat "$pin/state")" = file ]
refuse env YMIR_STATE_DIR="$t/unlinked/state" bash "$guard" "$t/unlinked"
[ ! -e "$t/unlinked/state" ]
echo 'ok conflicting, dangling, file and self targets preserved'

mv "$pin/state" "$t/file"
git -C "$pin" init -q
git -C "$pin" -c user.email=t@example.invalid -c user.name=test commit -q --allow-empty -m initial
mkdir -p "$pin/state" "$YMIR_RELEASES/shared/state"
printf 'private' >"$pin/state/record"
printf 'older' >"$YMIR_RELEASES/shared/state/record"
refuse bash "$root/bin/engine/runtime-deploy.sh" --no-restart
refuse bash "$root/bin/engine/runtime-seat.sh"
refuse bash "$root/bin/engine/pin-refresh.sh"
refuse bash "$root/bin/engine/release.sh" adopt
[ "$(cat "$pin/state/record")" = private ]
[ "$(cat "$YMIR_RELEASES/shared/state/record")" = older ]
[ ! -L "$pin" ]
mkdir -p "$YMIR_RELEASES_DIR/abcdef123456/state" "$YMIR_SHARED_DIR"
printf '{}\n' >"$YMIR_RELEASES_DIR/abcdef123456/RELEASE-MANIFEST.json"
printf 'retain' >"$YMIR_RELEASES_DIR/abcdef123456/state/record"
refuse bash "$root/bin/engine/release-flip.sh" "$YMIR_RELEASES_DIR/abcdef123456" --no-live --no-window
[ ! -L "$YMIR_CURRENT_LINK" ]
YMIR_RELEASES_KEEP=0 bash "$root/bin/engine/release-build.sh" --prune-only >"$t/prune" 2>&1
grep -q 'conflicting state' "$t/prune"
[ "$(cat "$YMIR_RELEASES_DIR/abcdef123456/state/record")" = retain ]
cmp "$state/record" "$t/original"
[ "$(readlink "$state/alias")" = record ]
[ "$state/runes.lock" -ef "$t/lock" ]
echo 'ok deployment, refresh, adoption, flip and pruning preserve conflicting data and the live lock'

# A clean adoption moves the checkout. The absolute link and the shared alias
# must keep pointing to the same files after the move and after a second run.
export YMIR_RUNTIME_DIR="$t/clean" YMIR_RELEASES="$t/clean-releases"
git clone -q "$pin" "$YMIR_RUNTIME_DIR"
bash "$root/bin/engine/release.sh" adopt >"$t/adopt"
bash "$root/bin/engine/release.sh" adopt >>"$t/adopt"
[ -L "$YMIR_RUNTIME_DIR" ]
bash "$guard" --check "$YMIR_RUNTIME_DIR" "$YMIR_RELEASES/shared"
[ "$YMIR_RUNTIME_DIR/state/runes.lock" -ef "$t/lock" ]
cmp "$YMIR_RELEASES/shared/state/record" "$t/original"
echo 'ok repeated release adoption preserves the lock and records'
