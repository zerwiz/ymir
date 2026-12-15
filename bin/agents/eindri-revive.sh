#!/usr/bin/env bash
# eindri-revive.sh — a worker's Claude session that came back WITHOUT the permissions it was seated with.
# card:
#   id: errand-revive
#   does: name a worker's Claude session restored without its seat permissions, and restart it with its original flags
#   when: revived worker refused every tool; claude --resume lost permissions; dontAsk lost after reboot
#   run: bin/agents/eindri-revive.sh check <errand>
#   effect: read, write
#   test: bin/agents/tests/test_eindri_revive.sh
#   reason: eindri-send.sh types a line and eindri-start.sh seats a NEW worker; neither restarts an existing session with its flags
# end card
#
# The fault (seen on a reboot, 2026-12-04, nine workers): herdr restores a worker's Claude session with
# `claude --resume <id>` and nothing else, so the revived session lost `--permission-mode dontAsk --settings
# <errand>.claude-settings.json` and was refused every tool. The pane looked alive; the work had stopped.
#
#   eindri-revive.sh check  <id>   ok · unpermitted · gone · skip · unknown — one word, then the evidence
#   eindri-revive.sh revive <id>   stop that session and start it again, in the same pane, with its original flags
#                                  and a "continue" message; the session id is kept (`--resume`), so no work is lost
#   eindri-revive.sh sweep         check every seat this machine launched; with --revive, restart the unpermitted
#
# `check` exits 0 for ok/skip, 3 for unpermitted/gone, 1 for unknown. `revive` exits 0 once the line is typed into the
# pane. A pane that is gone cannot be revived here: it names the road (a new seat through eindri-start.sh).
# The seat's flags come from what the launch wrote: <state>/eindri-briefs/<id>.claude-settings.json (rebuilt through
# claude-seat.sh when it is missing), and its pane and worktree from <state>/<id>.meta.
set -u
SCRIPT_DIR="$(dirname "${BASH_SOURCE[0]}")"; SCRIPT_DIR="$(readlink -f "$SCRIPT_DIR")"
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _c in "$SCRIPT_DIR/../vault/hoard-lib.sh" "$SCRIPT_DIR/../../bin/vault/hoard-lib.sh"; do
    [ -r "$_c" ] && { . "$_c"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _c
fi
command -v hoard_state_dir >/dev/null 2>&1 && hoard_state_dir YMIR_STATE_DIR 2>/dev/null
STATE="${YMIR_STATE_DIR:?no state shelf}"
CONTINUE="${YMIR_REVIVE_MESSAGE:-continue — your session was restarted with its original permissions; carry on from where you stopped.}"
# ONE LAUNCH MODE (plan 439): the seat, the revive and the liveness check read the same file.
SEAT_MODE="$(sed -n '1p' "$SCRIPT_DIR/../../.agents/harnesses/claude-seat.mode" 2>/dev/null | tr -d '[:space:]')"
[ -n "$SEAT_MODE" ] || SEAT_MODE=dontAsk

case "${1-}" in
  -h|--help|"") sed -n '13,25p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
ACTION="$1"; shift

meta_field() { sed -n "s/^$2=//p" "$STATE/$1.meta" 2>/dev/null | tail -1; }

# the agent process standing in a pane: "<pid>\t<cmdline>" of its foreground claude, or nothing
pane_claude() {  # <pane>
  command -v herdr >/dev/null 2>&1 || return 1
  herdr pane process-info --pane "$1" 2>/dev/null | python3 -c '
import json, sys
try:
    procs = json.load(sys.stdin)["result"]["process_info"].get("foreground_processes") or []
except Exception:
    raise SystemExit(1)
for p in procs:
    argv = p.get("argv") or []
    exe = (argv[0] if argv else p.get("name") or "").rsplit("/", 1)[-1]
    if exe == "claude" or p.get("name") == "claude":
        print("%s\t%s" % (p.get("pid"), p.get("cmdline") or " ".join(argv)))
        raise SystemExit(0)
raise SystemExit(1)'
}

pane_listed() { herdr pane list 2>/dev/null | grep -q "\"pane_id\"[[:space:]]*:[[:space:]]*\"$1\""; }

verdict() {  # <id> → "<word>\t<evidence>"
  local id=$1 pane harness claim hit cmd
  [ -f "$STATE/$id.meta" ] || { printf 'unknown\tno seat record for %s\n' "$id"; return; }
  claim="$(tail -n1 "$STATE/$id.status" 2>/dev/null)"
  case "$claim" in done:*|failed:*|needs-decision:*|paused:*) printf 'skip\tthe errand is closed: %.60s\n' "$claim"; return ;; esac
  harness="$(meta_field "$id" harness)"
  [ -z "$harness" ] || [ "$harness" = claude ] || { printf 'skip\tthe seat is %s, not claude\n' "$harness"; return; }
  pane="$(meta_field "$id" seat_pane)"; [ -n "$pane" ] || pane="$(meta_field "$id" window)"
  [ -n "$pane" ] || { printf 'unknown\tthe record names no pane\n'; return; }
  command -v herdr >/dev/null 2>&1 || { printf 'unknown\therdr is not on this machine\n'; return; }
  if hit="$(pane_claude "$pane")"; then
    cmd="${hit#*$'\t'}"
    case " $cmd " in
      *" --permission-mode $SEAT_MODE "*|*" --permission-mode=$SEAT_MODE "*)
        case "$cmd" in *--settings*) printf 'ok\t%s\n' "the claude in $pane carries its permission mode and settings"; return ;; esac ;;
    esac
    # A JUDGE PROFILE IS A PERMITTED PROFILE (P-0162): an acceptEdits seat carrying claude-judge.settings.json
    # was called refused while it was running its tools and giving verdicts. The judge's own profile is accepted.
    case "$cmd" in
      *claude-judge.settings.json*)
        case " $cmd " in
          *" --permission-mode acceptEdits "*|*" --permission-mode=acceptEdits "*)
            case "$cmd" in *--settings*) printf 'ok\t%s\n' "the claude in $pane is a judge with its own profile"; return ;; esac ;;
        esac ;;
    esac
    printf 'unpermitted\tthe claude in %s runs without its worker permissions: %s\n' "$pane" "$cmd"; return
  fi
  if pane_listed "$pane"; then printf 'gone\tthe pane %s holds no claude\n' "$pane"; else printf 'gone\tthe pane %s is gone\n' "$pane"; fi
}

check() {  # <id>
  local out word
  out="$(verdict "$1")"; word="${out%%$'\t'*}"
  printf '%s\t%s\n' "$word" "${out#*$'\t'}"
  case "$word" in ok|skip) return 0 ;; unpermitted|gone) return 3 ;; *) return 1 ;; esac
}

revive() {  # <id>
  local id=$1 out word pane wt hit pid cmd session settings line i
  out="$(verdict "$id")"; word="${out%%$'\t'*}"
  case "$word" in
    ok)   printf 'revive: %s already runs with its permissions — nothing to do\n' "$id"; return 0 ;;
    skip) printf 'revive: %s\n' "${out#*$'\t'}" >&2; return 1 ;;
    unknown) printf 'revive: %s\n' "${out#*$'\t'}" >&2; return 1 ;;
    gone) printf 'revive: %s\nhelp: the pane is gone; seat the errand again with bin/agents/eindri-start.sh\n' "${out#*$'\t'}" >&2; return 1 ;;
  esac
  pane="$(meta_field "$id" seat_pane)"; [ -n "$pane" ] || pane="$(meta_field "$id" window)"
  wt="$(meta_field "$id" worktree)"
  hit="$(pane_claude "$pane")" || return 1
  pid="${hit%%$'\t'*}"; cmd="${hit#*$'\t'}"
  # the session to resume: the one the revived claude was started with
  case "$cmd" in *"--resume "*) session="$(printf '%s' "${cmd#*--resume }" | awk '{print $1}')" ;; *) session="" ;; esac
  [ -n "$session" ] || session="$(herdr pane list 2>/dev/null | python3 -c '
import json, sys
pane = sys.argv[1]
try:
    for p in json.load(sys.stdin)["result"]["panes"]:
        if p.get("pane_id") == pane:
            print((p.get("agent_session") or {}).get("value") or ""); break
except Exception:
    pass' "$pane")"
  [ -n "$session" ] || { printf 'revive: no session id for %s — cannot resume it\n' "$id" >&2; return 1; }
  settings="$STATE/eindri-briefs/$id.claude-settings.json"
  if [ ! -f "$settings" ]; then
    mkdir -p "$STATE/eindri-briefs"
    bash "$SCRIPT_DIR/../seat/claude-seat.sh" settings "${wt:-$PWD}" "$settings" >/dev/null 2>&1 \
      || { printf 'revive: the settings file %s is missing and could not be rebuilt\n' "$settings" >&2; return 1; }
  fi
  # stop the permissionless session, then wait for the shell to come back
  kill -TERM "$pid" 2>/dev/null || true
  for i in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
  kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null
  line="cd $(printf '%q' "${wt:-$PWD}") && claude --resume $(printf '%q' "$session") --permission-mode $(printf '%q' "$SEAT_MODE") --settings $(printf '%q' "$settings") $(printf '%q' "$CONTINUE")"
  herdr pane run "$pane" "$line" >/dev/null 2>&1 || { printf 'revive: herdr refused to run the line in %s\n' "$pane" >&2; return 1; }
  printf 'revive: %s restarted in %s with --permission-mode %s --settings %s\n' "$id" "$pane" "$SEAT_MODE" "$settings"
}

case "$ACTION" in
  check)  [ $# -ge 1 ] || { echo "usage: eindri-revive.sh check <id>" >&2; exit 2; }; check "$1" ;;
  revive) [ $# -ge 1 ] || { echo "usage: eindri-revive.sh revive <id>" >&2; exit 2; }; revive "$1" ;;
  sweep)
    do_revive=0; [ "${1-}" = --revive ] && do_revive=1
    rc=0
    for f in "$STATE"/*.meta; do
      [ -f "$f" ] || continue
      id="$(basename "$f" .meta)"
      out="$(verdict "$id")"; word="${out%%$'\t'*}"
      [ "$word" = unpermitted ] || continue
      printf '"%s","unpermitted","%s"\n' "$id" "${out#*$'\t'}"
      rc=3
      [ "$do_revive" = 1 ] && { revive "$id" || true; }
    done
    exit "$rc" ;;
  *) echo "usage: eindri-revive.sh check|revive <id> | sweep [--revive]" >&2; exit 2 ;;
esac
