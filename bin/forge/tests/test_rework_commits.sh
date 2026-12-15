#!/usr/bin/env bash
# test_rework_commits.sh — plan 439: a rework ends with a commit or a loud rework-empty, and one launch mode.
#   · a rework acclaim with no new commit writes rework-empty, re-opens the PR item and wakes the arm (P-0132)
#   · a rework with a new commit writes no rework-empty
#   · rework-spawn reads the validated verdict record and keeps the home's harness (P-0119, P-0044/P-0108)
#   · one claude launch mode file is read by the launch shape, claude-seat and the liveness check (P-0122/P-0162)
# Hermetic: throwaway home/state, fake gh, stub well, throwaway git repository.
set -u
unset BROKK_STATE_OVERRIDE BROKK_DATA_OVERRIDE YMIR_DATA_DIR YMIR_BREAKER_DIR YMIR_HOARD_LIB_LOADED
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$(printf '%s' "$2" | head -5)"; return 0; }

mkdir -p "$T/bin" "$T/state/eindri-briefs" "$T/data" "$T/home/hodd/identity" "$T/proj"
cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
printf 'COMMENT %s\n' "$*" >>"$GHLOG"
GH
chmod +x "$T/bin/gh"
cat >"$T/mimir" <<'M'
#!/usr/bin/env bash
case "${1:-}" in recall) echo 'recall[1]{score,content}:' ;; observe) : ;; esac
M
chmod +x "$T/mimir"

export PATH="$T/bin:$PATH" HOME="$T/home" YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state" \
  BROKK_STATE_OVERRIDE="$T/state" YMIR_DATA_DIR="$T/data" GHLOG="$T/gh.log" \
  VEIL_ARM=off YMIR_REPLY_AUTO=0 YMIR_ACCLAIM_WELL="$T/mimir" YMIR_ACCLAIM_DECISION_DOOR=/nonexistent/decision \
  YMIR_FLEET_REGISTRY="$T/no-fleet.json" YMIR_OPERATOR_GITHUB=acme

# a repository: main has one commit, the rework branch has its judged head
git init -q -b main "$T/proj"
git -C "$T/proj" config user.email test@example.invalid
git -C "$T/proj" config user.name test
printf 'a\n' >"$T/proj/a"; git -C "$T/proj" add a; git -C "$T/proj" commit -q -m base
git -C "$T/proj" remote add origin https://github.com/acme/widget.git
git -C "$T/proj" checkout -q -b feature
printf 'b\n' >"$T/proj/b"; git -C "$T/proj" add b; git -C "$T/proj" commit -q -m judged
HEAD_ACCEPT="$(git -C "$T/proj" rev-parse HEAD)"
HEAD7="${HEAD_ACCEPT:0:7}"
ID="rework-7-$HEAD7"
printf 'mode=local-only\nworktree=%s\nlaunched=1\n' "$T/proj" >"$T/state/$ID.meta"
printf 'working: reworking\n' >"$T/state/$ID.status"

echo "rework is a commit or a refusal (P-0132)"

# 1 · no new commit: rework-empty is filed, the item is re-opened and the arm is woken
bash "$ROOT/bin/agents/eindri-acclaim.sh" "$ID" "$T/proj" --terminal done \
  --line "done: reworked it" --evidence "true" >"$T/acclaim.out" 2>&1
out="$(cat "$T/acclaim.out")"
REC="$T/state/rework-empty/pr-7-$ID.md"
[ -s "$REC" ] && grep -q 'no new commit' "$REC" && ok "a rework that ends with no commit files rework-empty with the reason" || bad "rework-empty record" "$out $(cat "$REC" 2>/dev/null)"
[ -e "$T/state/.rework/pr-7.reopen" ] && ok "the pull request item is re-opened" || bad "reopen marker"
grep -q 'rework-empty' "$T/state/.wake-queue" 2>/dev/null && ok "the arm is woken about the empty rework" || bad "wake" "$(cat "$T/state/.wake-queue" 2>/dev/null)"
grep -q '^COMMENT .*rework-empty' "$T/gh.log" 2>/dev/null && ok "the pull request is told the item is re-opened" || bad "PR comment" "$(cat "$T/gh.log" 2>/dev/null)"

# 2 · a new commit: no rework-empty
rm -rf "$T/state/rework-empty" "$T/state/.rework" "$T/state/.wake-queue" "$T/state/eindri-done" "$T/gh.log"
printf 'c\n' >"$T/proj/c"; git -C "$T/proj" add c; git -C "$T/proj" commit -q -m "the fix"
bash "$ROOT/bin/agents/eindri-acclaim.sh" "$ID" "$T/proj" --terminal done \
  --line "done: fixed it" --evidence "true" >/dev/null 2>&1
[ ! -e "$T/state/rework-empty/pr-7-$ID.md" ] && ok "a rework with a new commit files no rework-empty" || bad "false rework-empty"

echo "rework-spawn reads the verdict record and the home's harness (P-0119, P-0044, P-0108)"

# 3 · rework-spawn takes its verdict from judge_place's record, and its harness from agents.yaml
mkdir -p "$T/rstate/eindri-reports" "$T/rstate/.reviewed" "$T/rdata" "$T/rproj"
git -C "$T/rproj" init -q; git -C "$T/rproj" remote add origin https://github.com/acme/widget.git
printf 'agents:\n  sindri: { harness: claude, model: opus }\n' >"$T/agents.yaml"
cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
printf '{"headRefOid":"%s","headRefName":"eindri/widget-fix","title":"t","url":"https://github.com/acme/widget/pull/7","isDraft":false,"state":"OPEN"}' "${HEAD_X:?}"
GH
chmod +x "$T/bin/gh"
cat >"$T/rspawn" <<'SP'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$SPAWNLOG"
SP
chmod +x "$T/rspawn"
printf 'review=pr-acme--widget-7-review\ntask=pr-acme--widget-7-review\nrepo=acme/widget\npr=7\nhead=%s\n' "$HEAD_ACCEPT" >"$T/rstate/.reviewed/pr-acme--widget-7-review.judged"
touch -d '-1 minute' "$T/rstate/.reviewed/pr-acme--widget-7-review.judged"
cat >"$T/rstate/eindri-reports/pr-acme--widget-7-review.md" <<MD
# review

judged-head: $HEAD_ACCEPT

verdict[1]{result,count,list,seal}:
  "NEEDS-REWORK","2","1. fix the hinge 2. add the test","holds seal"
MD
out="$(PATH="$T/bin:$PATH" HEAD_X="$HEAD_ACCEPT" HEAD="$HEAD_ACCEPT" SPAWNLOG="$T/spawn.log" \
  YMIR_AGENTS_YAML="$T/agents.yaml" YMIR_STATE_DIR="$T/rstate" BROKK_STATE_OVERRIDE="$T/rstate" \
  BROKK_DATA_OVERRIDE="$T/rdata" YMIR_REWORK_SPAWN="$T/rspawn" YMIR_REWORK_PROJECT="$T/rproj" \
  YMIR_REWORK_REPLY_TO="arm:here" YMIR_REWORK_MAX_LIVE=0 \
  bash "$ROOT/bin/forge/rework-spawn.sh" 7 --repo acme/widget 2>&1)"
RC=$?
[ "$RC" = 0 ] && grep -q -- '--harness claude --model opus' "$T/spawn.log" \
  && ok "rework-spawn seats the home's harness/model from agents.yaml" || bad "harness from agents.yaml" "$out $(cat "$T/spawn.log" 2>/dev/null)"
[ -f "$T/rstate/verdicts/acme-widget-7/$HEAD_ACCEPT.json" ] \
  && grep -qx '1. fix the hinge' "$T/rdata"/rework-7-*/brief.md && grep -qx '2. add the test' "$T/rdata"/rework-7-*/brief.md \
  && ok "rework-spawn took its items from the validated verdict record" || bad "items from record" "$out $(cat "$T/rdata"/rework-7-*/brief.md 2>/dev/null)"

echo "one launch mode for a judge seat (P-0122, P-0125, P-0162)"

# 4 · the mode file is the one source read by the seat launch and the detector
MODE="$(sed -n '1p' "$ROOT/.agents/harnesses/claude-seat.mode" | tr -d '[:space:]')"
[ -n "$MODE" ] && [ "$MODE" = "$(bash "$ROOT/bin/seat/claude-seat.sh" mode)" ] \
  && ok "claude-seat mode and claude-seat.mode agree ($MODE)" || bad "mode source" "$MODE / $(bash "$ROOT/bin/seat/claude-seat.sh" mode)"
fn="$(sed -n '/^build_launch_command() {/,/^}/p' "$ROOT/bin/agents/einherjar-spawn.sh")"
shape="$(ROOT="$ROOT" HARNESS=claude MODEL=opus SEAT_ROLE=forseti bash -c "shell_quote() { printf \"'%s'\" \"\$1\"; }; $fn; build_launch_command /d/brief.md" 2>&1)"
printf '%s' "$shape" | grep -q -- "--permission-mode $MODE --settings" \
  && ok "einherjar-spawn launches claude in the one mode file's mode" || bad "launch mode" "$shape"

# 5 · the liveness check takes the same mode, and accepts a judge profile (P-0162)
mkdir -p "$T/rev/state/eindri-briefs" "$T/rev/bin" "$T/rev/wt"
cat >"$T/rev/bin/herdr" <<'H'
#!/usr/bin/env bash
. "$WORLD"
case "${1:-} ${2:-}" in
  "agent list") printf '{"result":{"agents":[{"agent":"claude","pane_id":"w1:p1","agent_status":"idle","cwd":"%s","foreground_cwd":"%s"}]}}\n' "$WT" "$WT" ;;
  "pane list") printf '{"result":{"panes":[{"pane_id":"w1:p1","agent_session":{"value":"sess-42"}}]}}\n' ;;
  "pane process-info") python3 -c 'import json,sys; c=sys.argv[1]; print(json.dumps({"result":{"process_info":{"foreground_processes":[{"argv":c.split(),"cmdline":c,"name":"claude","pid":1}]}}}))' "$CMD" ;;
  *) exit 1 ;;
esac
H
chmod +x "$T/rev/bin/herdr"; export WORLD="$T/rev/world"; WT="$T/rev/wt"
printf 'id=j1\nbackend=herdr\nharness=claude\nwindow=w1:p1\nworktree=%s\nseat_pane=w1:p1\nlaunched=1\n' "$WT" >"$T/rev/state/j1.meta"
printf 'working: judging\n' >"$T/rev/state/j1.status"
printf '{}' >"$T/rev/state/eindri-briefs/j1.claude-settings.json"
revcheck() { printf 'CMD=%q\n' "$1" >"$WORLD"; PATH="$T/rev/bin:$PATH" YMIR_STATE_DIR="$T/rev/state" \
  bash "$ROOT/bin/agents/eindri-revive.sh" check j1 2>&1; }
out="$(revcheck "/x/claude --permission-mode $MODE --settings $T/rev/state/eindri-briefs/j1.claude-settings.json --model sonnet")"
[ "${out%%$'\t'*}" = ok ] && ok "a claude seat in the file's mode is ok" || bad "mode ok" "$out"
out="$(revcheck "/x/claude --permission-mode acceptEdits --settings $ROOT/.agents/harnesses/claude-judge.settings.json")"
[ "${out%%$'\t'*}" = ok ] && ok "a judge profile (acceptEdits + claude-judge.settings.json) is accepted, not called refused" || bad "judge profile accepted" "$out"
out="$(revcheck "/x/claude --resume sess-42")"; rc=$?
[ "${out%%$'\t'*}" = unpermitted ] && [ "$rc" = 3 ] && ok "a bare restored session is still unpermitted" || bad "bare session" "$out rc=$rc"

printf '\ntest_rework_commits: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
