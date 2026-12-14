#!/usr/bin/env bash
# test_clients_door.sh — clients.sh list and show read the register of the home it is given (plan 128).
set -u
ROOT="$(CDPATH='' command cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/hodd/identity"
cat > "$T/hodd/identity/clients.yaml" <<'Y'
clients:
  - id: example-co
    name: Example Co
    state: lead
    served_by: example-house
Y
door() { HOME="$T" YMIR_HOME="$T" bash "$ROOT/bin/identity/clients.sh" "$@" 2>&1; }
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n' "$1"; fail=1; }

case "$(door list)" in *'"example-co","Example Co","lead","example-house"'*) ok "list prints the row" ;; *) bad "list: $(door list)" ;; esac
case "$(door show example-co)" in *'served_by: example-house'*) ok "show prints the entry" ;; *) bad "show: $(door show example-co)" ;; esac
if out="$(door show nobody)"; then bad "show of an unknown id passed"; else case "$out" in *"no client with id"*) ok "show refuses an unknown id by name" ;; *) bad "unknown id: $out" ;; esac; fi
if door show >/dev/null; then bad "show with no id passed"; else ok "show with no id is refused"; fi
exit "$fail"
