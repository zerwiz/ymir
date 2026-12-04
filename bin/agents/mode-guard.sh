#!/usr/bin/env bash
# mode-guard.sh — what a worker's mode allows, on two axes (plan 395 item 10).
#
#   mode-guard.sh brief <work> <perm>                    the paragraph a brief carries; exit 2 and the reason when invalid
#   mode-guard.sh check <work> <perm> <action> [<path>]  allow | ask | refuse, with the reason; exit 0 allow, 1 ask, 3 refuse
#
# work   what the worker is doing:  plan (reads, writes a plan) · build (changes code) · review (reads, writes its
#        report) · research (reads and searches, writes its report)
# perm   how freely it acts:  ask (every change is asked) · auto-edit (edits in its worktree without asking, anything
#        else is asked) · dont-ask (acts without asking, still inside its work mode)
# action read | edit | shell | network
# path   for an edit: the file. `review` and `research` may edit only a path under REPORT_DIR (env, default
#        eindri-reports) or the word `report`; `plan` only a path under plans/ or the word `plan`.
#
# The work mode is a wall that perm never moves: dont-ask on a review still refuses an edit of code. This door only
# decides; seating it in each harness's tool hook is the harness's own step.
#
# card:
#   id: mode-guard
#   does: say what a worker's work mode and permission mode allow, and write the brief paragraph that tells it
#   when: worker mode; review worker may not write; research worker; plan build review research
#   run: bin/agents/mode-guard.sh check review dont-ask edit bin/agents/mode-guard.sh
#   effect: read
#   test: bin/agents/tests/test_mode_guard.sh
#   reason: eindri-start seated every worker alike; this is the one place that knows the two axes and what review and research may write
# end card
set -u
WORKS="plan build review research"; PERMS="ask auto-edit dont-ask"
has_word() { case " $1 " in *" $2 "*) return 0 ;; esac; return 1; }
valid() {
  has_word "$WORKS" "$1" || { printf -- "--work must be one of: %s (got '%s')" "$WORKS" "$1"; return 2; }
  has_word "$PERMS" "$2" || { printf -- "--perm must be one of: %s (got '%s')" "$PERMS" "$2"; return 2; }
}
verb="${1-}"; work="${2-}"; perm="${3-}"
case "$verb" in
  brief)
    valid "$work" "$perm" || exit 2
    case "$work" in
      plan) may="read anything, search, and write the plan; it changes no code" ;;
      build) may="read, edit and run in its own worktree" ;;
      review) may="read anything and run read-only checks; it writes nothing but its own report" ;;
      research) may="read, search and fetch; it writes nothing but its own report" ;;
    esac
    case "$perm" in
      ask) how="every change is asked first" ;;
      auto-edit) how="edits in its own worktree need no asking; anything else is asked" ;;
      dont-ask) how="it acts without asking, inside the work mode, which a permission never widens" ;;
    esac
    printf '## Mode\n\nWork mode: %s: %s.\nPermission mode: %s: %s.\n' "$work" "$may" "$perm" "$how" ;;
  check)
    why="$(valid "$work" "$perm")" || { printf 'refuse: %s\n' "$why"; exit 3; }
    action="${4-}"; path="${5-}"; report="${REPORT_DIR:-eindri-reports}"
    case "$action" in
      read) echo "allow: reading is open in every mode"; exit 0 ;;
      edit)
        case "$work" in
          review|research)
            case "$path" in report|"$report"/*|*/"$report"/*) ;; *) echo "refuse: a $work worker writes only its own report"; exit 3 ;; esac ;;
          plan)
            case "$path" in plan|plans/*|*/plans/*) ;; *) echo "refuse: a plan worker writes only the plan"; exit 3 ;; esac ;;
        esac
        case "$perm" in ask) echo "ask: every change is asked in this permission mode"; exit 1 ;; *) echo "allow: an edit inside the work mode"; exit 0 ;; esac ;;
      shell|network)
        case "$work" in
          review|research|plan)
            if [ "$action" = shell ]; then echo "ask: a $work worker's shell is asked unless it only reads"; exit 1; fi ;;
        esac
        case "$perm" in dont-ask) echo "allow: dont-ask"; exit 0 ;; *) echo "ask: $action is asked in this permission mode"; exit 1 ;; esac ;;
      *) echo "refuse: unknown action '$action' (read, edit, shell, network)"; exit 3 ;;
    esac ;;
  -h|--help|"") sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; [ -n "$verb" ] && exit 0; exit 2 ;;
  *) printf 'error: unknown verb %s\nhelp: mode-guard.sh brief|check\n' "$verb" >&2; exit 2 ;;
esac
