#!/usr/bin/env bash
# test_claim_timeout.sh — a slow home door is bounded and names what it waits for (P-0107, P-0158; plan 448).
# A throwaway home whose ssh hangs, and a stand-in claim door that sleeps; nothing real is touched.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CLAIM="$ROOT/bin/agents/claim.sh"
GUARD="$ROOT/bin/gates/guards/claim-guard.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ok() { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n     %s\n' "$1" "${2-}"; fail=1; }
fail=0

# ── claim.sh: a hanging home-sync begin is cut at CLAIM_TIMEOUT and says what it waited for
H="$T/home"; mkdir -p "$H"
git -C "$H" init -q -b main
git -C "$H" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m seed
git -C "$H" remote add origin ssh://example.invalid/home.git
printf '#!/bin/sh\nsleep 5\n' > "$T/slow-ssh"; chmod +x "$T/slow-ssh"
out="$(YMIR_HOME="$H" HOME="$H" CLAIM_TIMEOUT=1 GIT_SSH_COMMAND="$T/slow-ssh" bash "$CLAIM" show 'pr:example/repo#1' 2>&1)"; rc=$?
printf '%s' "$out" | grep -q 'timed out after 1s waiting for the home clock refresh (home-sync begin)' \
  && ok "claim.sh show names the home clock wait and its budget" || bad "show timeout message" "$out"
out="$(YMIR_HOME="$H" HOME="$H" CLAIM_TIMEOUT=1 GIT_SSH_COMMAND="$T/slow-ssh" bash "$CLAIM" check 'pr:example/repo#1' --role coder --sync 2>&1)"; rc=$?
[ "$rc" = 2 ] && printf '%s' "$out" | grep -q 'timed out after 1s waiting for the claims ledger refresh' \
  && ok "claim.sh check --sync refuses to guess after the budget (exit 2)" || bad "check timeout" "rc=$rc $out"

# ── claim-guard: a slow claim door times out and fails open with the wait named
G="$T/guard"; mkdir -p "$G/bin/gates/guards" "$G/bin/agents"
cp "$GUARD" "$G/bin/gates/guards/claim-guard.sh"
printf '#!/usr/bin/env bash\nsleep 5\n' > "$G/bin/agents/claim.sh"; chmod +x "$G/bin/agents/claim.sh"
ZERO=0000000000000000000000000000000000000000
out="$(printf 'refs/heads/main aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa refs/heads/main %s\n' "$ZERO" \
  | CLAIM_GUARD_TIMEOUT=1 bash "$G/bin/gates/guards/claim-guard.sh" origin https://github.com/example/repo.git 2>&1)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'claim-guard: timed out after 1s waiting for the claims ledger' \
  && ok "claim-guard times out, names the wait, and fails open" || bad "guard timeout" "rc=$rc $out"

[ "$fail" = 0 ] && printf 'PASS test_claim_timeout\n' || printf 'FAIL test_claim_timeout\n'
exit "$fail"
