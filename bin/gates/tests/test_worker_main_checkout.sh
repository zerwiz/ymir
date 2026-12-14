#!/usr/bin/env bash
# test_worker_main_checkout.sh — a worker's commit in the main checkout is refused (P-0037): two workers once
# switched and edited ~/ymir instead of their own worktrees and nothing refused it.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
# never under the caller's TMPDIR: in a worker seat it lies under …/ymir/seats/, and then the plain-override case below
# would itself be a seat path and be refused (the judge of #1210)
T="$(mktemp -d /tmp/worker-main-checkout.XXXXXX)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }
G="$ROOT/bin/gates/guards/worker-checkout-guard.sh"
g() { env -u GIT_DIR -u GIT_WORK_TREE git -c user.name=t -c user.email=t@example.invalid -c core.hooksPath=/dev/null "$@"; }
g init -q "$T/main"; g -C "$T/main" commit -q --allow-empty -m one; g -C "$T/main" worktree add -q "$T/wt" -b errand
guard() { ( cd "$1" && shift && env -u BROKK_STATE_OVERRIDE "$@" bash "$G" 2>&1 ); }
SEAT="$T/xdg/ymir/seats/e1"
out="$(guard "$T/main" BROKK_STATE_OVERRIDE="$SEAT")"; [ $? = 1 ] && grep -q 'worktree' <<<"$out" && ok "a worker in the main checkout is refused and told where to go" || no "worker in main: $out"
guard "$T/wt" BROKK_STATE_OVERRIDE="$SEAT" >/dev/null && ok "a worker in its own worktree commits" || no "worktree refused"
guard "$T/main" >/dev/null && ok "the helm (no seat state) commits in the main checkout" || no "helm refused"
guard "$T/main" BROKK_STATE_OVERRIDE="$T/state" >/dev/null && ok "another state override is not a worker seat" || no "plain override refused"
grep -q 'worker-checkout-guard.sh' "$ROOT/.githooks/pre-commit" && ok "the pre-commit hook asks it" || no "pre-commit does not call the guard"
[ "$fail" = 0 ] && echo "test_worker_main_checkout: PASS" || echo "test_worker_main_checkout: FAIL"
exit "$fail"
