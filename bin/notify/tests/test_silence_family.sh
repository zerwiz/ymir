#!/usr/bin/env bash
# Silencing a watcher once quiets its next notice too, though each notice has its own key (P-0077).
# A temp home, dry runs only: nothing is sent.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/state" "$T/hodd/data" "$T/config"
send() { env YMIR_HOME="$T" YMIR_NOTIFY_HOST=testhost bash "$ROOT/bin/notify/send.sh" "$@" 2>&1; }
fail=0
ask() { send --source engine --severity HIGH --message "PR notice" --key "pr-watch:$1" --family pr-watch --dry-run; }

out="$(ask aaa)"
case "$out" in *'"silenced"'*) printf 'not ok - silent before anyone asked: %s\n' "$out"; fail=1 ;; *) printf 'ok - a notice goes out before a silence\n' ;; esac
send --silence testhost/pr-watch >/dev/null
out="$(ask bbb)"
case "$out" in *silenced*) printf 'ok - the next notice, with a new key, is silenced\n' ;; *) printf 'not ok - not silenced: %s\n' "$out"; fail=1 ;; esac
exit "$fail"
