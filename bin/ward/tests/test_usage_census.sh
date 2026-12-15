#!/usr/bin/env bash
# test_usage_census.sh — plan 416: an uncalled door is found, a called one is not, a verdict survives a run,
# and a new uncalled script is refused.
set -uo pipefail
ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
pass=0; fail=0
t() { local n=$1; shift; if "$@"; then printf '  ok   %s\n' "$n"; pass=$((pass+1)); else printf '  FAIL %s\n' "$n"; fail=$((fail+1)); fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/ymirhome" XDG_CONFIG_HOME="$T/cfg"; mkdir -p "$HOME" "$YMIR_HOME"
R="$T/repo"; mkdir -p "$R/bin/x" "$R/docs" "$R/tests"
g() { git -C "$R" -c user.email=a@b -c user.name=t "$@"; }
git init -q "$R"
echo 'bash bin/x/used.sh' >"$R/docs/how.md"
echo '#' >"$R/bin/x/used.sh"; echo '#' >"$R/bin/x/idle.sh"; echo '#' >"$R/bin/x/only_tested.sh"
echo '- idle.sh' >"$R/bin/x/INDEX.md"; echo 'bash bin/x/only_tested.sh' >"$R/tests/a.sh"
g add -A; g commit -qm one; g branch -M main
census() { bash "$ROOT/bin/ward/usage-census.sh" --repo "$R" "$@"; }
census write >"$T/w" 2>&1
P="$YMIR_HOME/hodd/docs/status/usage-census.md"
t "an uncalled door is listed (an INDEX line is not a call)" grep -q '`bin/x/idle.sh`' "$P"
t "a door only a test runs is listed" grep -q '`bin/x/only_tested.sh`' "$P"
t "a door a doc says to run is not" bash -c '! grep -q "bin/x/used.sh\`" "$0"' "$P"
t "the new rows are named" grep -q '^NEW.*bin/x/idle.sh' "$T/w"
sed -i '/idle.sh/ s/| owed |$/| retire |/' "$P"
census write >"$T/w" 2>&1
t "a verdict survives the next run" grep -q 'idle.sh.*| retire |' "$P"
t "and an old row is not new again" bash -c '! grep -q idle.sh "$0"' "$T/w"
g checkout -qb work; echo '#' >"$R/bin/x/born.sh"; g add -A; g commit -qm two
t "a new uncalled script is refused" bash -c '! bash "$0" --repo "$1" new --base main >/dev/null' "$ROOT/bin/ward/usage-census.sh" "$R"
echo 'bash bin/x/born.sh' >>"$R/docs/how.md"; g commit -qam three
t "named by a caller, it passes" census new --base main
printf '%s ok, %s failed\n' "$pass" "$fail"; [ "$fail" = 0 ]
