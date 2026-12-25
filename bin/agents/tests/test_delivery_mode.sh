#!/usr/bin/env bash
# test_delivery_mode.sh — plan 441 (P-0175): the errand record's delivery mode refuses a report-only may-not-push
# and a branch-only pull request, and the outward remote must be claimed by the operator's project registry.
set -u
# Hermetic: a worker seat exports its own errand's mode and id, and they would override every fixture below.
# The gate runs from worker seats too (pre-push, eindri-acclaim), so the test sets its own world.
unset YMIR_DELIVERY_MODE YMIR_ERRAND_ID YMIR_SMITH YMIR_SMITH_PR BROKK_STATE_OVERRIDE BROKK_MACHINE_STATE_DIR
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
D="$ROOT/bin/agents/delivery-mode.sh"
T="$(mktemp -d /tmp/delivery-mode.XXXXXX)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf '  ok   %s\n' "$1"; }; bad() { printf '  FAIL %s %s\n' "$1" "${2:-}"; fail=1; }
REAL_GIT="$(command -v git)"
mkdir -p "$T/home/hodd/identity" "$T/state" "$T/fakebin" "$T/fakegh"
cat >"$T/home/hodd/identity/projects.yaml" <<'YAML'
projects:
  - id: own
    git: {owner: o, repo: r}
  - id: ymir
    git: {owner: zerwiz, repo: ymir}
YAML
dm() { env YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state" bash "$D" "$@"; }

# 1. inference from the brief's own words (never the core's quoted laws)
inf() { printf '%s\n' "$1" | env YMIR_HOME="$T/home" bash "$D" infer - | tr -d '\n'; }
[ "$(printf '# Task\n\nREPORT ONLY. push nothing.\n' | env YMIR_HOME="$T/home" bash "$D" infer -)" = report ] && ok "REPORT ONLY infers report" || bad "report inference"
[ "$(printf '# Task\n\nBranch eindri/x. commit and PUSH your branch, but do NOT open a PR.\n' | env YMIR_HOME="$T/home" bash "$D" infer -)" = branch ] && ok "push branch / no PR infers branch" || bad "branch inference"
[ "$(printf '# Task\n\nFix it, push the branch and open a PR.\n' | env YMIR_HOME="$T/home" bash "$D" infer -)" = push ] && ok "open a PR infers push" || bad "push inference"
[ "$(printf '# Task\n\npush and merge your own clean PR\n' | env YMIR_HOME="$T/home" bash "$D" infer -)" = merge ] && ok "push and merge infers merge" || bad "merge inference"
[ "$(printf '# Task\n\nDo the work.\n\nNever push to main. The core says do not push without word.\n' | env YMIR_HOME="$T/home" bash "$D" infer -)" = "" ] && ok "the core's quoted no-push law is not the errand's mode" || bad "core law leaked into inference"

# 2. the record's delivery field controls allow
meta() { printf 'id=%s\ndelivery=%s\n' e1 "$1" >"$T/state/e1.meta"; }
meta report
[ "$(dm get --id e1)" = report ] && ok "meta delivery=report is read" || bad "meta read $(dm get --id e1)"
dm allow push --id e1 >/dev/null 2>&1 && bad "report allowed a push" || ok "report refuses push"
dm allow pr --id e1 >/dev/null 2>&1 && bad "report allowed a PR" || ok "report refuses gh pr create"
meta branch
dm allow push --id e1 >/dev/null 2>&1 && ok "branch allows push" || bad "branch push refused"
dm allow pr --id e1 >/dev/null 2>&1 && bad "branch allowed a PR" || ok "branch refuses gh pr create"
meta push
dm allow push --id e1 >/dev/null 2>&1 && dm allow pr --id e1 >/dev/null 2>&1 && ok "push allows push and PR" || bad "push refused"
dm allow merge-own --id e1 >/dev/null 2>&1 && bad "push allowed author merge" || ok "push does not allow author merge"
meta merge
dm allow merge-own --id e1 >/dev/null 2>&1 && ok "merge allows the author merge door" || bad "merge merge-own refused"

# 3. the remote owner is in the registry
dm owner o/r >/dev/null 2>&1 && ok "a registered owner/repo passes" || bad "registered repo refused"
dm owner https://github.com/o/r.git >/dev/null 2>&1 && ok "a registered remote URL passes" || bad "registered URL refused"
dm owner https://github.com/outside-owner/outside-repo.git >/dev/null 2>&1 && bad "an outside owner passed" || ok "an outside owner is refused"
dm owner /tmp/local-remote >/dev/null 2>&1 && ok "a local filesystem remote has no outward owner" || bad "local remote refused"

# 4. the smith's git shim enforces push and the main checkout
cat >"$T/fakebin/git" <<S
#!/usr/bin/env bash
if [ "\${1:-}" = push ]; then echo "REALGIT \$*"; exit 0; fi
exec "$REAL_GIT" "\$@"
S
chmod +x "$T/fakebin/git"
git init -q "$T/repo"; git -C "$T/repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m one
git -C "$T/repo" remote add origin https://github.com/o/r.git
gshim() { ( cd "$T/repo" && env PATH="$ROOT/bin/forge/smith-bin:$T/fakebin:$PATH" YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state" YMIR_ERRAND_ID=e1 YMIR_DELIVERY_MODE="$1" bash -c "$2" 2>&1 ); }
o="$(gshim report 'git push origin HEAD')"; rc=$?
[ "$rc" != 0 ] && grep -q 'mode is report' <<<"$o" && ok "git shim refuses a report-only push" || bad "report push rc=$rc: $o"
o="$(gshim branch 'git push origin HEAD')"; rc=$?
[ "$rc" = 0 ] && grep -q 'REALGIT push origin HEAD' <<<"$o" && ok "git shim allows a branch push" || bad "branch push rc=$rc: $o"
o="$(gshim push 'git push origin HEAD')"; rc=$?
[ "$rc" = 0 ] && ok "git shim allows a push to a registered remote" || bad "push allowed rc=$rc: $o"
o="$(gshim push 'git push https://github.com/bad/r.git HEAD')"; rc=$?
[ "$rc" != 0 ] && grep -q 'not in' <<<"$o" && ok "git shim refuses an unregistered remote owner" || bad "bad owner rc=$rc: $o"
# checkout in the main checkout is refused to a worker (P-0037), in its own worktree allowed
git -C "$T/repo" worktree add -q "$T/wt" -b errand
o="$(gshim branch 'git checkout -b mainline')"; rc=$?
[ "$rc" != 0 ] && grep -q 'main checkout' <<<"$o" && ok "git shim refuses checkout in the main checkout" || bad "main checkout checkout rc=$rc: $o"
o="$( cd "$T/wt" && env PATH="$ROOT/bin/forge/smith-bin:$T/fakebin:$PATH" YMIR_ERRAND_ID=e1 YMIR_DELIVERY_MODE=branch bash -c 'git checkout -b own-branch' 2>&1 )"; rc=$?
[ "$rc" = 0 ] && ok "git shim allows checkout in the errand worktree" || bad "worktree checkout rc=$rc: $o"

# 5. the smith's gh shim enforces pr create and strips attribution (both copies)
cat >"$T/fakegh/gh" <<'S'
#!/usr/bin/env bash
printf 'REALGH'
for a in "$@"; do printf ' [%s]' "$a"; done
printf '\n'
S
chmod +x "$T/fakegh/gh"
for SHIM in "$ROOT/bin/forge/smith-bin/gh" "$ROOT/bin/forge/smith-gh"; do
  short="${SHIM#"$ROOT/bin/forge/"}"
  ghrun() { env YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state" YMIR_SMITH=e1 YMIR_DELIVERY_MODE="$1" PATH="$T/fakegh:$ROOT/bin/forge/smith-bin:$PATH" bash "$SHIM" "${@:2}" 2>&1; }
  o="$(ghrun report pr create -R o/r --title Fix --body Body)"; rc=$?
  [ "$rc" != 0 ] && grep -q 'no pull request' <<<"$o" && ok "$short: report refuses gh pr create" || bad "$short report PR rc=$rc: $o"
  o="$(ghrun branch pr create -R o/r --title Fix --body Body)"; rc=$?
  [ "$rc" != 0 ] && grep -q 'mode is branch' <<<"$o" && ok "$short: branch refuses gh pr create" || bad "$short branch PR rc=$rc: $o"
  o="$(ghrun push pr create -R bad/r --title Fix --body Body)"; rc=$?
  [ "$rc" != 0 ] && grep -q 'not in' <<<"$o" && ok "$short: unregistered owner refuses gh pr create" || bad "$short bad owner rc=$rc: $o"
  body=$'## Summary\n\nChange.\n\nCo-Authored-By: Claude <noreply@anthropic.com>\nGenerated with [Claude Code](https://claude.com/claude-code)\n'
  o="$(ghrun push pr create -R o/r --title 'Fix' --body "$body")"; rc=$?
  [ "$rc" = 0 ] && grep -q 'REALGH' <<<"$o" && ! grep -qiE 'co-authored-by|generated with|claude' <<<"$o" && ok "$short: PR body attribution is stripped before gh" || bad "$short strip rc=$rc: $o"
  printf '%s' "$body" >"$T/body.md"
  o="$(ghrun push pr create -R o/r --title 'Fix' --body-file "$T/body.md")"; rc=$?
  [ "$rc" = 0 ] && ! grep -qiE 'co-authored-by|generated with|claude' <<<"$o" && ok "$short: --body-file attribution is stripped" || bad "$short body-file strip rc=$rc: $o"
done

# 6. the worker-hooks pre-push and Ymir's pre-push both ask the guard
o="$(printf 'refs/heads/e1 %s refs/heads/e1 0000000000000000000000000000000000000000\n' "$(git -C "$T/repo" rev-parse HEAD)" | env YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state" YMIR_ERRAND_ID=e1 YMIR_DELIVERY_MODE=report bash "$ROOT/bin/gates/worker-hooks/pre-push" origin https://github.com/o/r.git 2>&1)"; rc=$?
[ "$rc" != 0 ] && grep -q 'mode is report' <<<"$o" && ok "worker-hooks/pre-push refuses a report-only push" || bad "worker pre-push rc=$rc: $o"
grep -q 'delivery-mode.sh check-push-hook' "$ROOT/.githooks/pre-push" && ok "Ymir's pre-push asks the delivery guard" || bad "Ymir pre-push lacks the delivery guard"

# 7. the guard reads the record of the errand it is asked about, even from inside another worker's seat
meta report
o="$(env YMIR_DELIVERY_MODE=push YMIR_ERRAND_ID=other bash -c "unset YMIR_DELIVERY_MODE YMIR_ERRAND_ID; YMIR_HOME='$T/home' YMIR_STATE_DIR='$T/state' bash '$D' get --id e1")"
[ "$o" = report ] && ok "the test's own world ignores a seat's inherited mode" || bad "inherited seat env leaked: $o"

[ "$fail" = 0 ] && echo "test_delivery_mode: PASS" || echo "test_delivery_mode: FAIL"
exit "$fail"
