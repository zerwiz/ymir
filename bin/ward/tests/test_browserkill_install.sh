#!/usr/bin/env bash
# test_browserkill_install.sh — the tracer unit the installer writes is restarted daily and capped.
# No root, no systemd: the unit text is read out of the installer's own heredoc.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; I="$HERE/../browserkill-install.sh"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }
unit="$(sed -n '/^cat > "\$TRACE_UNIT" <<U$/,/^U$/p' "$I")"
svc="$(sed -n '/^\[Service\]$/,/^\[Install\]$/p' <<<"$unit")"
for line in Restart=always RuntimeMaxSec=1d MemoryMax=300M; do
  grep -qx "$line" <<<"$svc" && ok "the tracer unit carries $line" || no "the tracer unit lacks $line in [Service]"
done
grep -q 'SELFKILL' "$HERE/../browserkill.bt" && ok "the probe the installer seats keeps the self-kill stacks" || no "the probe lacks SELFKILL"
exit $fail
