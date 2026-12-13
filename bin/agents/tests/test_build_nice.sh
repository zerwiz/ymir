#!/usr/bin/env bash
# test_build_nice.sh — a heavy step runs under the ceiling, and its output and exit code pass through (plan 421).
#
#   · the ceiling is sized from the machine: CPUQuota is half the cores, as a percent (even inside a quota'd scope)
#   · each road builds its own line: scope (systemd-run + nice), nice (nice + ionice), darwin (nice + taskpolicy -b)
#   · inside a worker's ceiling scope the step stays in that scope (no second systemd-run)
#   · a leaked YMIR_CEILING_SCOPE that the kernel does not confirm never skips the ceiling
#   · output and exit code pass through unchanged on the nice road and, where a user manager answers, the scope road
#   · on the scope road the step stands in its own scope with CPUWeight 20 and the quota
# Fenced: nothing outside the test's own short-lived processes is touched; each scope it raises ends with its command.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
B="$ROOT/bin/agents/build-nice.sh"
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }

[ -x "$B" ] || { bad "bin/agents/build-nice.sh exists and is executable"; exit 1; }

cores="$(getconf _NPROCESSORS_ONLN)"
want="$(( cores * 50 ))%"
row="$("$B" ceiling | sed -n 2p)"
case "$row" in *"\"20\",\"$want\",\"20\",\"15\""*) ok "the ceiling is CPUWeight 20, CPUQuota $want (half of $cores cores), IOWeight 20, nice 15" ;;
  *) bad "ceiling: $row" ;; esac
[ "$(YMIR_BUILD_CPU_QUOTA=300 "$B" props | sed -n 4p)" = "CPUQuota=300%" ] && ok "the quota is overridable" || bad "quota override: $("$B" props)"

line="$(YMIR_BUILD_NICE_ROAD=scope YMIR_BUILD_NICE_DRY=1 "$B" --name ymir-t -- npm run typecheck)"
case "$line" in "systemd-run --user --scope --collect --quiet --unit=ymir-t -p CPUWeight=20 -p CPUQuota=$want -p IOWeight=20 -- nice -n 15 npm run typecheck")
  ok "scope road: systemd-run with the ceiling, then nice" ;; *) bad "scope road: $line" ;; esac
line="$(YMIR_BUILD_NICE_ROAD=nice YMIR_BUILD_NICE_DRY=1 "$B" -- make)"
case "$line" in "nice -n 15 ionice -c3 make"|"nice -n 15 make") ok "fallback road: nice -n 15 ionice -c3" ;; *) bad "fallback road: $line" ;; esac
line="$(YMIR_BUILD_NICE_ROAD=darwin YMIR_BUILD_NICE_DRY=1 "$B" -- make)"
case "$line" in "nice -n 15 taskpolicy -b make"|"nice -n 15 make") ok "macOS road: nice and taskpolicy -b" ;; *) bad "macOS road: $line" ;; esac
line="$(YMIR_BUILD_NICE_ROAD=inside YMIR_BUILD_NICE_DRY=1 "$B" -- make)"
[ "$line" = "nice -n 15 make" ] && ok "inside a worker's scope: the step stays in it, niced" || bad "inside road: $line"
line="$(YMIR_CEILING_SCOPE=not-my-scope.scope YMIR_BUILD_NICE_DRY=1 "$B" -- make)"
case "$line" in "nice -n 15 make") bad "a leaked YMIR_CEILING_SCOPE skipped the ceiling" ;; *) ok "a leaked YMIR_CEILING_SCOPE the kernel does not confirm is ignored" ;; esac

out="$(YMIR_BUILD_NICE_ROAD=nice "$B" -- sh -c 'echo out-line; echo err-line >&2; exit 7' 2>&1)"; rc=$?
[ "$rc" = 7 ] && printf '%s' "$out" | grep -q out-line && printf '%s' "$out" | grep -q err-line \
  && ok "nice road: output and exit code (7) pass through" || bad "nice road: rc=$rc out=$out"
n="$(YMIR_BUILD_NICE_ROAD=nice "$B" -- sh -c 'cut -d" " -f19 /proc/self/stat' 2>/dev/null)"
[ "${n:-0}" -ge 15 ] 2>/dev/null && ok "nice road: the step runs at nice 15 or lower priority ($n)" || bad "nice road nice: $n"
"$B" 2>/dev/null; [ $? = 2 ] && ok "nothing to run is a usage error (2)" || bad "usage exit"

if command -v systemd-run >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
  u="ymir-test-build-nice-$$"
  out="$(YMIR_BUILD_NICE_ROAD=scope "$B" --name "$u" -- sh -c '
    cat /proc/self/cgroup
    systemctl --user show -p CPUWeight -p CPUQuotaPerSecUSec -p IOWeight '"$u"'.scope
    cut -d" " -f19 /proc/self/stat
    exit 5' 2>&1)"; rc=$?
  [ "$rc" = 5 ] && ok "scope road: the exit code (5) passes through" || bad "scope road rc=$rc"
  printf '%s' "$out" | grep -q "/$u.scope\$" && ok "scope road: the step stands in its own scope ($u.scope)" || bad "scope road cgroup: $out"
  printf '%s' "$out" | grep -q '^CPUWeight=20$' && printf '%s' "$out" | grep -q '^IOWeight=20$' \
    && printf '%s' "$out" | grep -q "^CPUQuotaPerSecUSec=$(( cores / 2 ))\(\.5[0-9]*\)\{0,1\}s\$" \
    && ok "scope road: CPUWeight=20, IOWeight=20, CPUQuota=$want" || bad "scope road props: $out"
  [ "$(printf '%s' "$out" | tail -n1)" -ge 15 ] 2>/dev/null && ok "scope road: the step runs at nice 15 or lower priority" || bad "scope road nice: $out"
else
  ok "scope road: clean skip — no systemd user manager here"
fi

[ "$fail" = 0 ] && printf 'PASS  test_build_nice\n' || printf 'FAIL  test_build_nice\n'
exit "$fail"
