#!/usr/bin/env bash
# test_ear_flat_install.sh — the ear's doors start from the flat install (~/.fleet), where no tree is above them.
# 2026-12-14: snotra-detect.service died on `//bin/gates/loud-stop.sh: No such file or directory`.
set -uo pipefail
ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
fail=0; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/.fleet" "$T/home"
for n in detect capture live; do
  cp "$ROOT/systems/snotra/services/ear/snotra-$n.sh" "$T/.fleet/"
  # no helper beside it, then with it: neither may stop on the source line
  for beside in no yes; do
    [ "$beside" = yes ] && cp "$ROOT/bin/gates/loud-stop.sh" "$T/.fleet/"
    out="$(cd "$T" && env -i PATH="$PATH" HOME="$T/home" YMIR_LOUD_STOP_NOTIFY=0 timeout 20 bash "$T/.fleet/snotra-$n.sh" no-such-verb 2>&1 </dev/null)"
    case "$out" in
      *"loud-stop.sh: No such file"*) printf '  FAIL %s (helper beside: %s): %s\n' "$n" "$beside" "$out"; fail=1 ;;
      *) printf '  ok   %s starts from the flat install (helper beside: %s)\n' "$n" "$beside" ;;
    esac
  done
  rm -f "$T/.fleet/loud-stop.sh"
done
exit "$fail"
