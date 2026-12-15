#!/usr/bin/env bash
# test_hooks_seated.sh — plan 441 (P-0144/P-0037/P-0181): hooks are checked/seated at seat time, a plain
# project repository gets Ymir's worker hooks, and commit-msg strips AI attribution before the maker ward.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
unset BROKK_ROOT_OVERRIDE BROKK_STATE_OVERRIDE BROKK_CONFIG_OVERRIDE BROKK_DATA_OVERRIDE BROKK_HOME
H="$ROOT/bin/gates/hooks-seated.sh"
T="$(mktemp -d /tmp/hooks-seated.XXXXXX)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf '  ok   %s\n' "$1"; }; bad() { printf '  FAIL %s %s\n' "$1" "${2:-}"; fail=1; }
g() { git -c user.email=t@t -c user.name=t "$@"; }
mkdir -p "$T/home"

# 1. a checkout that ships .githooks must have them seated; --check refuses until --seat sets hooksPath
R="$T/ymir-like"; git init -q "$R"; mkdir -p "$R/.githooks"
for h in pre-commit commit-msg pre-push; do printf '#!/bin/sh\nexit 0\n' >"$R/.githooks/$h"; chmod +x "$R/.githooks/$h"; done
echo x >"$R/a"; g -C "$R" add a; g -C "$R" -c core.hooksPath=/dev/null commit -qm base
bash "$H" --check "$R" >/dev/null 2>&1 && bad ".githooks repo passed with no hooksPath" || ok "a .githooks repo with no hooksPath is refused"
bash "$H" --seat "$R" >/dev/null 2>&1 && [ "$(git -C "$R" config --get core.hooksPath)" = .githooks ] && bash "$H" --check "$R" >/dev/null 2>&1 \
  && ok "--seat sets core.hooksPath=.githooks and --check passes" || bad "seat/check .githooks repo"

# 2. a plain project repository gets Ymir's worker hooks in its worktree config
P="$T/plain"; git init -q "$P"; echo x >"$P/a"; g -C "$P" add a; g -C "$P" -c core.hooksPath=/dev/null commit -qm base
bash "$H" --check "$P" >/dev/null 2>&1 && bad "plain repo passed with no hooks" || ok "a plain repo with no hooks is refused"
bash "$H" --seat "$P" --ymir "$ROOT" >/dev/null 2>&1 && bash "$H" --check "$P" >/dev/null 2>&1 \
  && ok "--seat gives a plain repo the worker hooks and --check passes" || bad "seat/check plain repo"
hp="$(git -C "$P" config --get core.hooksPath 2>/dev/null || true)"
case "$hp" in */bin/gates/worker-hooks) ok "the plain repo's hooksPath points at Ymir's worker-hooks" ;; *) bad "plain hooksPath=$hp" ;; esac

# 3. commit-msg strips AI attribution trailers/footers before the maker ward sees them
MSG="$T/message"
printf 'Fix the gate\n\nA real body.\n\nCo-Authored-By: Claude <noreply@anthropic.com>\nGenerated with [Claude Code](https://claude.com/claude-code)\n' >"$MSG"
( cd "$P" && bash "$ROOT/bin/gates/worker-hooks/commit-msg" "$MSG" ) || bad "worker commit-msg failed"
grep -qiE 'co-authored-by|generated with|claude' "$MSG" && bad "worker commit-msg left attribution: $(cat "$MSG")" || ok "worker commit-msg strips attribution"
printf 'Fix the gate\n\nA real body.\n\nCo-Authored-By: Claude <noreply@anthropic.com>\n🤖 Generated with [Claude Code]\n' >"$MSG"
( cd "$ROOT" && YMIR_HOME="$T/home" bash .githooks/commit-msg "$MSG" ) >/dev/null 2>&1 || true
grep -qiE 'co-authored-by|generated with|claude' "$MSG" && bad "Ymir commit-msg left attribution: $(cat "$MSG")" || ok "Ymir commit-msg strips attribution before maker-guard"

# 4. pre-commit refuses a worker's commit in the main checkout, passes in its worktree
M="$T/main"; git init -q "$M"; echo x >"$M/a"; g -C "$M" add a; g -C "$M" -c core.hooksPath=/dev/null commit -qm base
g -C "$M" worktree add -q "$M/.yggdrasil/e1" -b e1
out="$( cd "$M" && BROKK_STATE_OVERRIDE="$T/xdg/ymir/seats/e1" bash "$ROOT/bin/gates/worker-hooks/pre-commit" 2>&1 )"; rc=$?
[ "$rc" != 0 ] && grep -q 'main checkout' <<<"$out" && ok "worker pre-commit refuses the main checkout" || bad "main checkout rc=$rc: $out"
( cd "$M/.yggdrasil/e1" && BROKK_STATE_OVERRIDE="$T/xdg/ymir/seats/e1" bash "$ROOT/bin/gates/worker-hooks/pre-commit" ) >/dev/null 2>&1 \
  && ok "worker pre-commit passes in its worktree" || bad "worktree pre-commit refused"

# 5. eindri-start refuses to seat when a Ymir-like checkout has no gates seated
U="$T/unseated"; git init -q "$U"; mkdir -p "$U/.githooks"
for h in pre-commit commit-msg pre-push; do printf '#!/bin/sh\nexit 0\n' >"$U/.githooks/$h"; chmod +x "$U/.githooks/$h"; done
echo x >"$U/a"; g -C "$U" add a; g -C "$U" -c core.hooksPath=/dev/null commit -qm base
out="$( cd "$U" && env HOME="$T/home" YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" YMIR_DATA_DIR="$T/home/hodd/data" \
  YMIR_SETTINGS_DIR="$T/home/config" YMIR_HERDR_PANES=0 YMIR_ENGINE=off YMIR_CLAIMS=off YMIR_GOVERNOR=off \
  bash "$ROOT/bin/agents/eindri-start.sh" "# Task\n\nBuild the thing properly and report." --role sindri 2>&1 )"; rc=$?
[ "$rc" != 0 ] && grep -q 'hooks-seated' <<<"$out" && ok "eindri-start refuses a checkout with unseated gates" || bad "eindri-start rc=$rc: $out"
grep -q 'hooks-seated.sh' "$ROOT/bin/agents/eindri-start.sh" && grep -q 'hooks-seated.sh' "$ROOT/bin/agents/einherjar-spawn.sh" && grep -q 'hooks-seated.sh' "$ROOT/bin/seat/herdr-run.sh" \
  && ok "all three seat roads check hooks before seating" || bad "a seat road does not check hooks"

[ "$fail" = 0 ] && echo "test_hooks_seated: PASS" || echo "test_hooks_seated: FAIL"
exit "$fail"
