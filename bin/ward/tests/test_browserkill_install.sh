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
# plan 444 (P-0085): the installer carries a version self-test, and a kernel rename fails it before install
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
cat >"$T/bin/bpftrace" <<'B'
#!/bin/sh
echo "probe loaded" >&2
exit 0
B
chmod +x "$T/bin/bpftrace"
PATH="$T/bin:$PATH" bash "$I" --self-test >/dev/null 2>&1 && ok "self-test passes when the probe loads" || no "self-test passes when the probe loads"
cat >"$T/bin/bpftrace" <<'B'
#!/bin/sh
echo "ERROR: Struct/union of type 'struct kernfs_node' does not contain a field named 'parent'" >&2
exit 1
B
chmod +x "$T/bin/bpftrace"
out="$(PATH="$T/bin:$PATH" bash "$I" --self-test 2>&1)"; rc=$?
[ "$rc" != 0 ] && ok "a kernel rename fails the self-test" || no "a kernel rename fails the self-test"
grep -q "does not contain a field named 'parent'" <<<"$out" && ok "the failure names the bpftrace reason" || no "the failure names the bpftrace reason"
grep -q 'self_test "$HERE/browserkill.bt"' "$I" && ok "the installer runs the self-test before installing" || no "the installer runs the self-test before installing"
exit $fail
