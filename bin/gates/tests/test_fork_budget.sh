#!/usr/bin/env bash
# test_fork_budget.sh — the fork budget fails a tool that forks per item and passes one that reads once (plan 448).
set -u
ROOT="$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
FC="$ROOT/bin/gates/forkcount.sh"
CFG="$ROOT/config/fork-budget.yaml"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n     %s\n' "$1" "${2-}"; fail=1; }

[ -f "$CFG" ] && ok "config/fork-budget.yaml exists" || bad "budget file missing"
for row in capabilities secret-guard config-scan skill-index-scan claim-list claim-guard home-door-begin; do
  bash "$FC" --list | grep -q "^$row	" && ok "the budget has a row for $row" || bad "no row for $row"
done

cat > "$T/fixture.sh" <<'FIX'
#!/usr/bin/env bash
set -euo pipefail
root="$1"; n="$2"; mkdir -p "$root/items"
i=1; while [ "$i" -le "$n" ]; do : > "$root/items/$i"; i=$((i + 1)); done
FIX
chmod +x "$T/fixture.sh"

# The three measuring cases need strace; where it is absent they are named skips, never silent passes, and the
# --require case below proves the gate is loud about it.
HAVE_STRACE=0; command -v strace >/dev/null 2>&1 && HAVE_STRACE=1
skip() { printf 'skip %s (strace is not installed here)\n' "$1"; }

cat > "$T/grow.yaml" <<YAML
version: 1
tools:
  grow:
    fixture: "bash $T/fixture.sh {root} {n}"
    run: "bash -c 'for f in {root}/items/*; do /bin/true; done'"
    n: 2
    budget: 500
    slack: 2
YAML
if [ "$HAVE_STRACE" = 1 ]; then
out="$(bash "$FC" --config "$T/grow.yaml" 2>&1)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q '"grow","FAIL"' && printf '%s' "$out" | grep -q 'forks grew with N' \
  && ok "a per-item loop is refused for growing with N" || bad "growth not refused" "rc=$rc $out"
else skip "a per-item loop is refused for growing with N"; fi

cat > "$T/flat.yaml" <<YAML
version: 1
tools:
  flat:
    fixture: "bash $T/fixture.sh {root} {n}"
    run: "bash -c 'ls {root}/items >/dev/null'"
    n: 2
    budget: 60
    slack: 3
YAML
if [ "$HAVE_STRACE" = 1 ]; then
out="$(bash "$FC" --config "$T/flat.yaml" 2>&1)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q '"flat","PASS"' \
  && ok "a one-pass reader passes at N and 10N" || bad "flat reader failed" "rc=$rc $out"
else skip "a one-pass reader passes at N and 10N"; fi

cat > "$T/over.yaml" <<YAML
version: 1
tools:
  over:
    fixture: "bash $T/fixture.sh {root} {n}"
    run: "bash -c 'for i in 1 2; do /bin/true; done'"
    n: 2
    budget: 0
    slack: 5
YAML
if [ "$HAVE_STRACE" = 1 ]; then
out="$(bash "$FC" --config "$T/over.yaml" 2>&1)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'over budget' \
  && ok "a row over its budget is refused" || bad "budget not enforced" "rc=$rc $out"
else skip "a row over its budget is refused"; fi

# Without a strace the gate cannot measure: it says so loudly, and --require turns that into a failure (exit 3).
out="$(FORKCOUNT_STRACE=/nonexistent/strace bash "$FC" --config "$T/flat.yaml" 2>&1)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q '"flat","SKIP"' && printf '%s' "$out" | grep -q 'NOT MEASURED on this machine: flat' \
  && ok "an unmeasurable row is a SKIP that says NOT MEASURED" || bad "missing strace not loud" "rc=$rc $out"
out="$(FORKCOUNT_STRACE=/nonexistent/strace bash "$FC" --check --require --config "$T/flat.yaml" 2>&1)"; rc=$?
[ "$rc" = 3 ] && ok "--require refuses a row that cannot be measured (exit 3)" || bad "--require did not refuse" "rc=$rc $out"
out="$(FORKCOUNT_REQUIRE=1 FORKCOUNT_STRACE=/nonexistent/strace bash "$FC" --config "$T/flat.yaml" 2>&1)"; rc=$?
[ "$rc" = 3 ] && ok "FORKCOUNT_REQUIRE=1 does the same" || bad "env require did not refuse" "rc=$rc $out"

out="$(bash "$FC" --check 2>&1)"; rc=$?
[ "$rc" = 0 ] && ! printf '%s' "$out" | grep -q '"FAIL"' \
  && ok "every configured hot-path tool stays under its fork budget" || bad "real rows" "rc=$rc $out"

[ "$fail" = 0 ] && printf 'PASS test_fork_budget\n' || printf 'FAIL test_fork_budget\n'
exit "$fail"
