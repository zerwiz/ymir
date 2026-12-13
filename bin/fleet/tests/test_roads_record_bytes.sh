#!/usr/bin/env bash
# test_roads_record_bytes.sh — a probe line cut mid-character never stops the roads record (2026-12-13).
# `cut -c` on a seat whose ssh session runs in the C locale counts bytes, so a Norse letter can arrive split in two.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { printf 'ok - %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'not ok - %s\n' "$1"; [ -n "${2:-}" ] && printf '    %s\n' "$2"; fail=$((fail+1)); }
printf 'seatA\x1fdev\x1fuser\x1fdeclared\nseatB\x1fheart\x1fuser\x1fdeclared\n' > "$T/hosts"
# seatA's answer ends in the first byte of "ó" (0xC3) and a stray continuation byte: invalid UTF-8
printf 'ssh\tanswered\tabc123\t0.5\t0\tok\t2026-12-13 04:11 rc 0 \xc3 \xb3Gr\xc3\n' > "$T/seatA"
printf 'ssh\tanswered\tdef456\t0.1\t0\tok\tfine\n' > "$T/seatB"
out="$(python3 "$ROOT/bin/fleet/roads_record.py" measured "$T" 1 seatB "" 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "a probe with a split character is read (exit 0)" || bad "a probe with a split character is read" "rc=$rc: $(printf '%s' "$out" | tail -1)"
case "$out" in *seatA*seatB*|*seatB*seatA*) ok "both seats are in the record" ;; *) bad "both seats are in the record" "$out" ;; esac
case "$out" in *'"road": "ssh"'*|*'"road":"ssh"'*) ok "the bad seat's road is still read as ssh" ;; *) bad "the bad seat's road is still read as ssh" "$out" ;; esac
printf 'roads-record-bytes: %s passed, %s failed\n' "$pass" "$fail"; [ "$fail" = 0 ]
