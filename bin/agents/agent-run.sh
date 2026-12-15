#!/usr/bin/env bash
# agent-run.sh — run one agent's errand through the harness the Allfather chose.
#
#   bin/agents/agent-run.sh <agent> "<task>"
#   bin/agents/agent-run.sh --selftest       # smoke-test every harness's one-shot form with a stub binary
#
# The harness and model come from config/agents.yaml via bin/fleet/agents-config.sh.
# Any harness on PATH can be chosen per agent (pi | opencode | claude | codex |
# gemini | hermes | …), so the same smith can be run on whichever CLI you prefer.
# A kind the home names (bin/seat/harness-kind.sh) runs through its adapter: an sdk-tui kind takes one turn with
# `<program> run -p "<task>"`, its model judged by bin/seat/sdk-tui-launcher.sh.
set -u

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# The one-shot form per harness. ONE function so --selftest exercises the exact invocation
# a real run uses (plan 437, P-0182: hermes takes -z PROMPT, never a bare PROMPT).
SCOPE=()
scoped() { [ "${#SCOPE[@]}" -gt 0 ] && SCOPE[5]="ymir-agent-run-${_errand:-agent}-$$-$1"; }

one_shot() {  # <harness> <model> <task>  (execs; call in a subshell to test)
  local h=$1 m=$2 t=$3
  case "$h" in
    pi)       exec ${SCOPE[@]+"${SCOPE[@]}"} pi --print --model "$m" "$t" ;;
    opencode) # `--agent` works when the agent is a primary (apply emits primaries)
              scoped 1; ${SCOPE[@]+"${SCOPE[@]}"} opencode run --agent "${AGENT:-selftest}" "$t" && exit 0
              scoped 2; exec ${SCOPE[@]+"${SCOPE[@]}"} opencode run -m "$m" "$t" ;;
    claude)   exec ${SCOPE[@]+"${SCOPE[@]}"} claude -p ${m:+--model "$m"} "$t" ;;
    codex)    exec ${SCOPE[@]+"${SCOPE[@]}"} codex exec "$t" ;;
    gemini)   exec ${SCOPE[@]+"${SCOPE[@]}"} gemini -p "$t" ;;
    qwen)     exec ${SCOPE[@]+"${SCOPE[@]}"} qwen -p "$t" ;;
    hermes)   exec ${SCOPE[@]+"${SCOPE[@]}"} hermes -z ${m:+-m "$m"} "$t" ;;
    *)        printf 'error: harness not wired: %s\nhelp: pick pi|opencode|claude|codex|gemini|qwen|hermes in config/agents.yaml\n' "$h" >&2; exit 1 ;;
  esac
}

# Smoke-test every harness's one-shot form against a no-op prompt with a stub binary.
# No model, catalog or key is touched: this proves the ARGV SHAPE each harness is handed.
selftest() {
  local tmp fail=0 h model token log rc prompt
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/agent-run-selftest.XXXXXX")" || return 1
  prompt="no-op: reply OK and stop"
  for h in pi opencode claude codex gemini qwen hermes; do
    mkdir -p "$tmp/$h"
    log="$tmp/$h.args"
    cat >"$tmp/$h/$h" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$@" > "$log"
exit 0
STUB
    chmod +x "$tmp/$h/$h"
    model="selftest-model"
    case "$h" in
      pi) token="--print" ;;
      opencode) token="run" ;;
      claude) token="-p" ;;
      codex) token="exec" ;;
      gemini) token="-p" ;;
      qwen) token="-p" ;;
      hermes) token="-z" ;;
    esac
    ( PATH="$tmp/$h:$PATH" AGENT="selftest"; one_shot "$h" "$model" "$prompt" ) >/dev/null 2>&1
    rc=$?
    if [ "$rc" = 0 ] && [ -f "$log" ] \
       && grep -Fxq -- "$token" "$log" \
       && grep -Fxq -- "$prompt" "$log" \
       && { [ "$h" != "hermes" ] || [ "$(head -1 "$log")" = "-z" ]; }; then
      :
    else
      printf 'FAIL  %s: exit=%s token=%s args=%s\n' "$h" "$rc" "$token" "$(tr '\n' ' ' < "$log" 2>/dev/null)" >&2
      fail=$((fail + 1))
    fi
  done
  rm -rf "$tmp"
  if [ "$fail" -eq 0 ]; then
    printf 'agent_run_selftest[7]{harness,state,argv}:\n'
    printf '  "pi","ok","--print --model provider/model TASK"\n'
    printf '  "opencode","ok","run --agent NAME TASK"\n'
    printf '  "claude","ok","-p --model MODEL TASK"\n'
    printf '  "codex","ok","exec TASK"\n'
    printf '  "gemini","ok","-p TASK"\n'
    printf '  "qwen","ok","-p TASK"\n'
    printf '  "hermes","ok","-z PROMPT"\n'
    return 0
  fi
  printf 'agent_run_selftest[1]{harness,state,why}:\n  "all","FAIL","%s harness form(s) wrong"\n' "$fail"
  return 1
}

case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  --selftest) selftest; exit $? ;;
esac

AGENT="${1:-}"; shift || true
TASK="${*:-}"
[ -n "$AGENT" ] && [ -n "$TASK" ] || { printf 'error: usage: bin/agents/agent-run.sh <agent> "<task>"\n' >&2; exit 2; }

HARNESS="$("$SCRIPT_DIR/../fleet/agents-config.sh" get "$AGENT" harness 2>/dev/null)"
MODEL="$("$SCRIPT_DIR/../fleet/agents-config.sh" get "$AGENT" model 2>/dev/null)"
[ -n "$HARNESS" ] || { printf 'error: unknown agent %s\nhelp: bin/fleet/agents-config.sh show\n' "$AGENT" >&2; exit 1; }

have() { command -v "$1" >/dev/null 2>&1; }

# THE CEILING (plan 421): the whole run stands in its own scope under the build ceiling of build-nice.sh, so the
# harness and all it starts (browsers, test servers) inherit it, and bin/seat/errand-procs.py reaps what it leaves
# once it has ended. A run already inside a ceiling scope stays in it. YMIR_AGENT_SCOPE=0 runs it bare.
SCOPE=()
if [ -x "$SCRIPT_DIR/../seat/agent-scope.sh" ] && [ "${YMIR_AGENT_SCOPE:-1}" != "0" ] && [ -z "${YMIR_CEILING_SCOPE:-}" ]; then
  _errand="$(printf '%s' "$AGENT" | tr -c 'A-Za-z0-9:_.-' '-')"
  # the worktree link only for a run inside a linked worktree (its .git is a file); elsewhere the record names no tree
  _cwd=/; [ -f "$PWD/.git" ] && _cwd="$PWD"
  SCOPE=("$SCRIPT_DIR/../seat/agent-scope.sh" --ceiling --errand "agent-run-$_errand" --name "ymir-agent-run-$_errand-$$" --cwd "$_cwd" --)
fi
scoped() { [ "${#SCOPE[@]}" -gt 0 ] && SCOPE[5]="ymir-agent-run-$_errand-$$-$1"; }   # <n>: one unit name per scope

# A kind the home names, seated by the sdk-tui adapter: its launcher is the one judge of its program and its model.
if [ "$("$SCRIPT_DIR/../seat/harness-kind.sh" adapter "$HARNESS" 2>/dev/null)" = sdk-tui ]; then
  LAUNCHER="$SCRIPT_DIR/../seat/sdk-tui-launcher.sh"
  PROG="$("$LAUNCHER" bin --kind "$HARNESS")" || exit 1
  ROAD="$("$LAUNCHER" model --kind "$HARNESS" ${MODEL:+"$MODEL"})" || exit 3
  printf 'agent-run[1]{agent,harness,road}:\n  "%s","%s","%s"\n' "$AGENT" "$HARNESS" "$(printf '%s' "$ROAD" | tr '\t' ' ')" >&2
  # One turn on the program's own agent. Its Claude Code road is interactive only, so a Claude row runs the
  # program's own default sign-in here.
  case "$ROAD" in
    claude-code*) exec ${SCOPE[@]+"${SCOPE[@]}"} "$PROG" run -p "$TASK" --policy auto-edit ;;
    *)            exec ${SCOPE[@]+"${SCOPE[@]}"} "$PROG" run -p "$TASK" --model "${ROAD#*$'\t'}" --policy auto-edit ;;
  esac
fi

run() { one_shot "$HARNESS" "$MODEL" "$TASK"; }

# The allow-list (2026-11-12): only the models this operator approved may run. Claude
# never takes another harness's `provider/model`, so the list's `defaults.claude` is
# used. A model the list refuses never launches (bin/model/model-allow.sh).
if [ "$HARNESS" = claude ]; then case "$MODEL" in */*|default) MODEL="" ;; esac; fi
ALLOW_OUT="$("$SCRIPT_DIR/../model/model-allow.sh" check "$MODEL" --harness "$HARNESS" --for "agent-run:$AGENT" 2>/dev/null)"
ALLOW_RC=$?
ALLOW_ROW="$(printf '%s\n' "$ALLOW_OUT" | python3 -c '
import json, sys
rows = sys.stdin.read().splitlines()
c = json.loads("[" + rows[1].strip() + "]") if len(rows) > 1 else ["", "", "", "refused", "", "the allow-list door gave no answer"]
print("\x1f".join([c[3], c[2], c[5]]))' 2>/dev/null)"
IFS=$'\x1f' read -r ALLOW_VERDICT ALLOW_MODEL ALLOW_WHY <<<"$ALLOW_ROW"
if [ "$ALLOW_RC" -ne 0 ] || [ "${ALLOW_VERDICT:-refused}" = refused ]; then
  printf 'refused: %s (%s on %s)\nhelp: bin/model/model-allow.sh list\n' "${ALLOW_WHY:-the allow-list refused this model}" "$AGENT" "$HARNESS" >&2
  exit 3
fi
[ -n "$ALLOW_MODEL" ] && MODEL="$ALLOW_MODEL"

# The model name itself is judged at the door of the caller (plan 437): a name this
# machine's catalogue does not list refuses here, naming the nearest listed model.
if [ -x "$SCRIPT_DIR/../model/catalog.sh" ] && [ -n "${MODEL:-}" ] && [ "$MODEL" != default ]; then
  _req="$(bash "$SCRIPT_DIR/../model/catalog.sh" --require "$MODEL" --harness "$HARNESS" 2>&1)" || {
    printf '%s\n' "$_req" | grep -E '^(refused:|help:)' >&2 || printf '%s\n' "$_req" >&2
    exit 3
  }
fi
have "$HARNESS" || { printf 'error: harness %s is not on PATH (%s)\n' "$HARNESS" "$AGENT" >&2; exit 1; }
printf 'agent-run[1]{agent,harness,model}:\n  "%s","%s","%s"\n' "$AGENT" "$HARNESS" "$MODEL" >&2
run
