#!/usr/bin/env bash
# test_groa_dns_wait.sh — groa-update waits for DNS before updating the apps and skips quietly when offline (PR 1307).
# The block is lifted out of groa-update.sh itself; the resolvers are stubs on a private PATH.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
G="$ROOT/bin/agents/groa-update.sh"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; }

src="$(sed -n '/GROA-DNS-BEGIN/,/GROA-DNS-END/p' "$G")"
[ -n "$src" ] && ok "the DNS block is in groa-update.sh" || { bad "no DNS block"; exit 1; }
tail="$(sed -n '/^  if \[ "\$_apps_online" != 1 \]; then/,/^  fi$/p' "$G" | sed '/notify\/send.sh/,+1d')"
[ -n "$tail" ] && ok "the skip/update branch is in groa-update.sh" || { bad "no branch"; exit 1; }

T="$(mktemp -d "${TMPDIR:-/tmp}/groa-dns.XXXXXX")"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
stub() { printf '#!/bin/sh\n%s\n' "$2" > "$T/bin/$1"; chmod +x "$T/bin/$1"; }
reset() { find "$T/bin" -mindepth 1 -delete; for t in seq grep sed sleep touch; do ln -sf "$(command -v $t)" "$T/bin/$t"; done; rm -f "$T/ran"; }

SCRIPT_DIR="$ROOT/bin/agents"; APPROOT="$T/root"
gstep() { shift 2; "$@"; }
run_block() {
  ( PATH="$T/bin"; export YMIR_GROA_DNS_TRIES=2 YMIR_GROA_DNS_WAIT=0
    eval "$src"
    eval "$(printf '%s' "$tail" | sed 's#"\$APPROOT/bin/apps/apps.sh" update --all#touch '"$T"'/ran#')" ) 2>&1
}

reset; stub getent 'exit 2'
out="$(run_block)"
printf '%s' "$out" | grep -q '^apps: skipped — offline' && ok "(a) DNS down prints the skip line" || bad "(a) skip line: $out"
[ ! -e "$T/ran" ] && ok "(a) DNS down runs no apps step" || bad "(a) apps step ran"

reset; stub getent 'exit 0'
out="$(run_block)"
[ -e "$T/ran" ] && ok "(b) DNS up runs apps update --all" || bad "(b) apps step did not run: $out"

reset; stub dscacheutil 'echo "ip_address: 140.82.0.1"'
out="$(run_block)"
[ -e "$T/ran" ] && ok "(c) no getent (macOS), dscacheutil up, runs the update" || bad "(c) did not run: $out"

reset; stub dscacheutil 'exit 0'
out="$(run_block)"
printf '%s' "$out" | grep -q 'apps: skipped' && ok "(c) no getent, dscacheutil finds nothing, skips" || bad "(c) skip: $out"

reset
out="$(run_block)"
[ -e "$T/ran" ] && ok "(c) no resolver tool at all runs the update" || bad "(c) no-tool did not run: $out"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
