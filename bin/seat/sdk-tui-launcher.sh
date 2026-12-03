#!/usr/bin/env bash
# sdk-tui-launcher.sh — the ONE launch door for the `sdk-tui` adapter, as opencode-launcher.sh is OpenCode's.
#
# The `sdk-tui` adapter seats a terminal coding agent built on an agent SDK: one program that thinks either through
# the unmodified `claude` program (`--claude-code`) or through its own agent on a sign-in (`--login …`), and does the
# work with its own tools, policy and approvals. The kind's private name, its program and its variable prefix come
# from the home (bin/seat/harness-kind.sh, `config/harness-kinds`); none of them is written in this public tree.
#
# Two roads for the thinking:
#   the Claude Code road (default)   <program> --claude-code --model opus|sonnet|…
#       the real `claude` program with the operator's own Claude login thinks. Only this road uses a Claude
#       subscription; the agent's own engine never signs in to one, and nothing here poses as Claude Code.
#   the OpenCode road                <program> --login opencode-go|opencode-zen --model <id> [--effort E]
#       the program's own agent on an OpenCode sign-in; the key is read by reference, never from a flag.
#
# What the launch line carries, and why each part is load-bearing:
#   --mode auto        edits and commands run without asking (push, network and publishing still ask). Auto's
#                      one-time confirmation is written for the worktree in the program's own permissions.json.
#   --sandbox off      the published choice: the program's bubblewrap sandbox hides $HOME and makes .git read-only,
#                      and it offers no writable root, so a sandboxed worker could neither commit nor run the
#                      doors that write $YMIR_HOME/state (eindri-acclaim.sh, reply.sh). The policy still applies and
#                      its floor still refuses. The missing extension point is named in the fix note.
#   --prompt-template <file> --prompt-template eindri-brief
#                      the program takes no prompt argument: the brief becomes a template for this run only, and
#                      the second flag runs it at start, so the brief is the worker's first message. `$` is
#                      doubled, because a template expands `$1`, `$@` and `${…}`.
#   <PREFIX>_EXTENSIONS_DIRS=<tree>/.agents/harness/sdk-tui/extensions
#                      the house's extension (`ymir.eindri`): its `stop` hook will not let an errand end without
#                      its report, and answers the sender at turn end. Granted here. (Hooks fire on the program's
#                      own agent; its Claude Code road runs no extension hook — see the fix note.)
#
# Usage:
#   sdk-tui-launcher.sh bin     --kind K                          the program, resolved by PATH
#   sdk-tui-launcher.sh model   --kind K [M] [--effort E]         road<TAB>model, or a refusal (exit 3)
#   sdk-tui-launcher.sh prepare --kind K --cwd D                  trust D, confirm Auto there, grant the extension
#   sdk-tui-launcher.sh print   --kind K --cwd D --brief F [--name N] [--model M] [--effort E]
#                                                                 prepare the seat, print the launch line
#   sdk-tui-launcher.sh check   --kind K                          the program is present and offers the flags used
#
# Exit: 0 ok · 1 refused (no program, a step failed, unknown kind) · 2 usage · 3 a model it does not serve here.

# card:
#   id: sdk-tui-launcher
#   does: seat an SDK-built terminal coding agent as a worker: its launch line, model road and first message
#   when: start a worker of a kind the home maps to sdk-tui; which models can that worker run on
#   run: bin/seat/sdk-tui-launcher.sh print --kind <kind> --cwd <worktree> --brief <file>
#   effect: write
#   test: bin/agents/tests/test_sdk_tui_kind.sh
#   reason: no launcher could seat a program that takes its brief as a template and its policy as a mode
# end card
set -u
VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TREE="$(cd "$SCRIPT_DIR/../.." && pwd)"
EXT_DIR="$TREE/.agents/harness/sdk-tui/extensions"
EXT_ID="ymir.eindri"
TEMPLATE_NAME="eindri-brief"

case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac

q() { printf '%q' "$1"; }

ACTION=$1; shift
KIND=""; MODEL=""; EFFORT=""; BRIEF=""; CWD=""; NAME=""
while [ $# -gt 0 ]; do
  case "$1" in
    --kind)   KIND=${2-}; shift 2 ;;
    --model)  MODEL=${2-}; shift 2 ;;
    --effort) EFFORT=${2-}; shift 2 ;;
    --brief)  BRIEF=${2-}; shift 2 ;;
    --cwd)    CWD=${2-}; shift 2 ;;
    --name)   NAME=${2-}; shift 2 ;;
    -*) printf 'error: unknown flag %s\nhelp: sdk-tui-launcher.sh --help\n' "$1" >&2; exit 2 ;;
    *)  if [ "$ACTION" = model ] && [ -z "$MODEL" ]; then MODEL=$1; shift; continue; fi
        printf 'error: unexpected argument %s\nhelp: sdk-tui-launcher.sh --help\n' "$1" >&2; exit 2 ;;
  esac
done
case "$EFFORT" in ""|default|low|medium|high|xhigh|max) ;; *) printf 'error: --effort takes low|medium|high|xhigh|max (got %s)\n' "$EFFORT" >&2; exit 2 ;; esac
[ "$EFFORT" = default ] && EFFORT=""
[ -n "$KIND" ] || { printf 'error: --kind is required (a kind the home maps to sdk-tui)\nhelp: bin/seat/harness-kind.sh list\n' >&2; exit 2; }

ROW="$("$SCRIPT_DIR/harness-kind.sh" resolve "$KIND")" || exit 1
IFS=$'\t' read -r _K ADAPTER PROGRAM PREFIX CONFIG_FOLDER HINT <<<"$ROW"
if [ "$ADAPTER" != sdk-tui ]; then
  printf 'error: kind %s is seated by %s, not by sdk-tui\n' "$KIND" "$ADAPTER" >&2; exit 1
fi
[ -n "$PROGRAM" ] && [ -n "$PREFIX" ] && [ -n "$CONFIG_FOLDER" ] || {
  printf 'error: the home'"'"'s row for %s is incomplete (program, env-prefix and config-folder are needed)\nhelp: bin/seat/harness-kind.sh --help\n' "$KIND" >&2; exit 1; }
INSTALL_HINT="help: ${HINT:-install $PROGRAM}"

program_bin() {  # -> the program, by PATH; never a guessed path
  local b
  b="$(command -v "$PROGRAM" 2>/dev/null || true)"
  [ -n "$b" ] && [ -x "$b" ] && { printf '%s\n' "$b"; return 0; }
  printf 'error: %s is not installed on this machine (%s is not on PATH)\n%s\n' "$KIND" "$PROGRAM" "$INSTALL_HINT" >&2
  return 1
}

# The model road. A model the program does not serve here is a refusal, never a guess.
#   none                          -> the Claude Code road, by the errand's weight (opus for high|xhigh|max, else sonnet)
#   opus|sonnet|haiku|claude-*    -> the Claude Code road, as the allow-list names Claude (claude-seat.sh model)
#   claude/… anthropic/…          -> the same
#   opencode-go/<id> opencode-zen/<id> -> the OpenCode road, when the catalogue lists it and the allow-list allows it
model_road() {  # <model> <effort> -> "road<TAB>model"
  local m="$1" e="$2" out
  case "$m" in
    ""|default) case "$e" in high|xhigh|max) m=opus ;; *) m=sonnet ;; esac ;;
  esac
  case "$m" in
    opencode-go/*|opencode-zen/*)
      local login="${m%%/*}" id="${m#*/}" token
      [ -n "$id" ] || { printf 'refused: %s names no model\n' "$m" >&2; return 3; }
      token="$m"; [ "$login" = opencode-zen ] && token="opencode/$id"   # the catalogue lists Zen as `opencode`
      if ! "$TREE/bin/model/catalog.sh" --has "$token" >/dev/null 2>&1; then
        printf 'refused: %s cannot be seated on %s — the catalogue does not list it on this machine\nhelp: bin/model/catalog.sh\n' "$KIND" "$m" >&2
        return 3
      fi
      if ! out="$("$TREE/bin/model/model-allow.sh" check "$token" --harness opencode --for "sdk-tui:$KIND" 2>&1)"; then
        printf 'refused: the allow-list does not allow %s for a %s seat\n%s\nhelp: bin/model/model-allow.sh list\n' "$m" "$KIND" "$out" >&2
        return 3
      fi
      printf '%s\t%s\n' "$login" "$id" ;;
    */*/*) printf 'refused: %s does not serve %s\n' "$KIND" "$m" >&2; return 3 ;;
    claude/*|anthropic/*|[!/]*[!/])
      case "$m" in claude/*|anthropic/*) ;; */*) model_refuse "$m"; return 3 ;; esac
      # stdout alone is the model's name; what the allow-list says on stderr is kept for a refusal
      local why; why="$(mktemp)"
      if ! out="$("$TREE/bin/seat/claude-seat.sh" model "$m" 2>"$why")" || [ -z "$out" ]; then
        printf 'refused: %s cannot be seated on %s on the Claude Code road\n%s\n' "$KIND" "$m" "$(cat "$why")" >&2
        rm -f "$why"; return 3
      fi
      rm -f "$why"
      out="$(printf '%s\n' "$out" | tail -n 1)"
      # with no allow-list on the machine, claude-seat.sh answers its table header, not a name (a fault of that
      # door, named in the fix note): the request is then served as the CLI resolves it, as that warning says
      case "$out" in *[!A-Za-z0-9._:-]*|"") out="${m#*/}" ;; esac
      printf 'claude-code\t%s\n' "$out" ;;
    *) model_refuse "$m"; return 3 ;;
  esac
}

model_refuse() {  # <model>
  printf 'refused: %s does not serve %s — it takes a Claude model (opus, sonnet, haiku) on the Claude Code road, or opencode-go/<id>, opencode-zen/<id>\nhelp: bin/model/catalog.sh\n' "$KIND" "$1" >&2
}

permissions_file() {  # the program's own per-user permissions file, where it publishes it
  local dir_var="${PREFIX}_CONFIG_DIR"
  if [ -n "${!dir_var:-}" ]; then printf '%s/permissions.json\n' "${!dir_var}"
  elif [ -n "${XDG_CONFIG_HOME:-}" ]; then printf '%s/%s/permissions.json\n' "$XDG_CONFIG_HOME" "$CONFIG_FOLDER"
  else printf '%s/.config/%s/permissions.json\n' "$HOME" "$CONFIG_FOLDER"; fi
}

confirm_auto() {  # <dir> — Auto chosen and confirmed for this one folder; every other key of the file kept
  python3 - "$(permissions_file)" "$1" <<'PY'
import json, os, sys
path, project = sys.argv[1], os.path.realpath(sys.argv[2])
try:
    with open(path, encoding="utf-8") as fh:
        text = fh.read()
    doc = json.loads(text) if text.strip() else {}
except FileNotFoundError:
    doc = {}
except ValueError as exc:
    sys.exit(f"error: {path} is not valid JSON ({exc}); it was left as it is")
if not isinstance(doc, dict):
    sys.exit(f"error: {path} is not a JSON object; it was left as it is")
tools = doc.setdefault("tools", {})
projects = tools.setdefault("projects", {})
entry = projects.get(project) or {}
entry.update({"mode": "auto", "auto_confirmed": True})
entry.setdefault("allow", [])
projects[project] = entry
os.makedirs(os.path.dirname(path), exist_ok=True)
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    fh.write(json.dumps(doc, indent=2) + "\n")
os.replace(tmp, path)
PY
}

prepare() {  # <cwd> — trust, Auto, the extension's grant. Each step says what it did.
  local cwd="$1" bin ext="no"
  bin="$(program_bin)" || return 1
  [ -d "$cwd" ] || { printf 'error: no folder at %s\n' "$cwd" >&2; return 1; }
  "$bin" trust "$cwd" >/dev/null 2>&1 \
    || { printf 'error: %s could not mark %s trusted\nhelp: %s trust %s\n' "$PROGRAM" "$cwd" "$bin" "$cwd" >&2; return 1; }
  confirm_auto "$cwd" || return 1
  if [ -r "$EXT_DIR/ymir-eindri/extension.toml" ]; then
    if env "${PREFIX}_EXTENSIONS_DIRS=$EXT_DIR" "$bin" extensions grant "$EXT_ID" >/dev/null 2>&1; then ext="granted"
    else printf 'sdk-tui-launcher: the %s extension could not be granted — its stop hook will not fire\n' "$EXT_ID" >&2; fi
  fi
  printf 'sdk-tui-launcher[1]{kind,cwd,trusted,mode,extension}:\n  "%s","%s","yes","auto (confirmed)","%s"\n' "$KIND" "$cwd" "$ext" >&2
}

case "$ACTION" in
  bin) program_bin || exit 1 ;;
  model) model_road "$MODEL" "$EFFORT"; exit $? ;;
  prepare)
    [ -n "$CWD" ] || { printf 'usage: sdk-tui-launcher.sh prepare --kind K --cwd <dir>\n' >&2; exit 2; }
    prepare "$CWD" || exit 1 ;;
  check)
    bin="$(program_bin)" || exit 1
    help="$("$bin" --help 2>&1 || true)"; missing=""
    for f in --claude-code --mode --sandbox --prompt-template --login; do
      case "$help" in *"$f"*) ;; *) missing="$missing $f" ;; esac
    done
    if [ -n "$missing" ]; then
      printf 'error: %s does not offer%s — it is older than this seat expects\n%s\n' "$PROGRAM" "$missing" "$INSTALL_HINT" >&2
      exit 1
    fi
    printf 'sdk-tui-launcher[1]{kind,program,version,state}:\n  "%s","%s","%s","ok"\n' "$KIND" "$bin" "$("$bin" --version 2>/dev/null | head -1)" ;;
  print)
    [ -n "$CWD" ] && [ -n "$BRIEF" ] || { printf 'usage: sdk-tui-launcher.sh print --kind K --cwd <dir> --brief <file> [--name N] [--model M] [--effort E]\n' >&2; exit 2; }
    [ -r "$BRIEF" ] || { printf 'error: no brief at %s\n' "$BRIEF" >&2; exit 1; }
    bin="$(program_bin)" || exit 1
    road_line="$(model_road "$MODEL" "$EFFORT")" || exit 3
    road="${road_line%%$'\t'*}"; rmodel="${road_line#*$'\t'}"
    prepare "$CWD" || exit 1
    # The brief as a one-run template: a description, then the brief with `$` doubled (the template's escape).
    tdir="$(dirname "$BRIEF")/${NAME:-$(basename "$BRIEF" .md)}.sdk-tui"
    mkdir -p "$tdir" || { printf 'error: cannot write %s\n' "$tdir" >&2; exit 1; }
    tfile="$tdir/$TEMPLATE_NAME.md"
    { printf -- '---\ndescription: the errand this worker was seated for\n---\n'
      sed 's/\$/$$/g' "$BRIEF"; } >"$tfile" || { printf 'error: cannot write %s\n' "$tfile" >&2; exit 1; }
    line="env ${PREFIX}_EXTENSIONS_DIRS=$(q "$EXT_DIR") $(q "$bin")"
    if [ "$road" = claude-code ]; then
      line+=" --claude-code --model $(q "$rmodel")"
    else
      line+=" --login $(q "$road") --model $(q "$rmodel")"
      [ -n "$EFFORT" ] && line+=" --effort $(q "$EFFORT")"
    fi
    line+=" --mode auto --sandbox off --prompt-template $(q "$tfile") --prompt-template $TEMPLATE_NAME"
    printf 'sdk-tui-launcher[1]{kind,road,model,template}:\n  "%s","%s","%s","%s"\n' "$KIND" "$road" "$rmodel" "$tfile" >&2
    printf '%s\n' "$line" ;;
  *) printf 'error: unknown action %s\nhelp: bin/seat/sdk-tui-launcher.sh --help\n' "$ACTION" >&2; exit 2 ;;
esac
