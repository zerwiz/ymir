#!/usr/bin/env bash
# test_ymir_delegates_to_pin.sh — the npm-installed `ymir` runs the runtime's doors (plan 365): a released package
# that is older than the pin must not answer "unknown door" for a door the pin has.
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
pkg="$W/lib/node_modules/@zerwiz/ymir"
mkdir -p "$pkg/bin/engine" "$W/rt/bin/engine" "$W/home"
cp "$ROOT/bin/engine/ymir.js" "$pkg/bin/engine/ymir.js"
printf "process.stdout.write('RUNTIME ' + process.argv.slice(2).join(' ') + '\\\\n');\n" >"$W/rt/bin/engine/ymir.js"
fails=0
chk() { if [ "$2" = "$3" ]; then printf '  %-52s PASS\n' "$1"; else printf '  %-52s FAIL (want %s got %s)\n' "$1" "$2" "$3"; fails=$((fails+1)); fi; }
run() { HOME="$W/home" YMIR_RUNTIME="$W/rt" YMIR_HOME="$W/home/y" NO_COLOR=1 YMIR_NO_UPDATE_CHECK=1 timeout 30 node "$@" 2>&1; }
chk "a packaged ymir hands a door to the runtime" "RUNTIME work status" "$(run "$pkg/bin/engine/ymir.js" work status | tail -1)"
chk "install stays with the package" 0 "$(run "$pkg/bin/engine/ymir.js" install --help | grep -c '^RUNTIME')"
chk "--version names the package" 0 "$(run "$pkg/bin/engine/ymir.js" --version | grep -c '^RUNTIME')"
chk "YMIR_NO_DELEGATE keeps the package" 0 "$(YMIR_NO_DELEGATE=1 run "$pkg/bin/engine/ymir.js" nosuchdoor | grep -c '^RUNTIME')"
mkdir -p "$W/clone/bin/engine"; cp "$ROOT/bin/engine/ymir.js" "$W/clone/bin/engine/ymir.js"
chk "a git clone runs itself" 0 "$(run "$W/clone/bin/engine/ymir.js" nosuchdoor | grep -c '^RUNTIME')"
rm "$W/rt/bin/engine/ymir.js"
chk "no runtime: the package answers" 1 "$(run "$pkg/bin/engine/ymir.js" nosuchdoor | grep -c 'unknown door')"
[ "$fails" = 0 ] && { echo "ymir-delegates-to-pin: PASS"; exit 0; }; echo "ymir-delegates-to-pin: $fails FAILED" >&2; exit 1
