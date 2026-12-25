#!/usr/bin/env bash
# herdr-names.sh — the one grammar for the names Ymir gives its herdr panes and agents (plan 460).
#
#   herdr-names.sh make <kind> <id>     print the stable name, e.g. `eindri:audit-459-fixes`
#   herdr-names.sh id <name>            the id inside a name (a bare legacy name is its own id)
#   herdr-names.sh kind <name>          the kind of a name, or `legacy` for a name outside the grammar
#   herdr-names.sh check <name>         exit 0 when the name follows the grammar, 1 when it does not
#   herdr-names.sh set <pane> <name>    give the pane label AND the herdr agent the same name
#   herdr-names.sh arm-seat             the arm's name on this seat: `arm:<primary>` from .ymir-seat
#
# card:
#   id: herdr-names
#   does: make, parse and apply the one naming grammar for Ymir's herdr panes and agents (arm, eindri, review, nornir, shell)
#   when: naming a herdr pane; seating an agent; reading which errand or arm a herdr agent is; a pane shows a terminal title
#   run: bin/seat/herdr-names.sh make <kind> <id> | id <name> | kind <name> | check <name> | set <pane> <name> | arm-seat
#   effect: read, write
#   test: bin/seat/tests/test_herdr_names.sh
#   reason: each launcher spelled its own name (pi:NAME, reviewer, nornir-update, a bare errand id, none); one grammar needs one home
# end card
#
# The grammar (workspace labels are not touched; they stay as they are):
#   arm:<seat>          the arm holder, the helm            arm:forseti
#   eindri:<errand-id>  an Eindri worker                    eindri:audit-459-fixes
#   review:<target>     a reviewer or judge seat            review:pr-1310 · review:ymir
#   nornir:<job>        a Nornir job's pane                 nornir:groa-update
#   shell               a plain shell (no id)
# A finished pane keeps its name; herdr's own status says `done`.
#
# Why one file: the arm's panes showed `reviewer`, `nornir-update`, `None` and terminal titles such as
# `π - 2ca983f45b81` that change with every release directory, so the one arm looked like six. Every
# launcher now names its pane through `herdr_name`, and every reader strips the kind with `herdr_name_id`,
# so an errand id still finds its pane whichever form herdr holds.
#
# Source it (`. bin/seat/herdr-names.sh`) for the functions, or run it for the verbs above.
# Env: YMIR_SEAT_FILE  the seat file read by arm-seat (default ~/.pi/agent/extensions/.ymir-seat)
#      HERDR_BIN       the herdr binary (default: herdr)

HERDR_NAME_KINDS="arm eindri review nornir"

# <id> -> the id made safe for a name: no spaces, no colons, no quotes; empty stays empty.
herdr_name_clean() {
  printf '%s' "${1-}" | tr -s ' \t:/"'"'"'' '-' | tr -cd '[:alnum:]._@+-' | sed 's/^-*//; s/-*$//'
}

herdr_name() {  # <kind> [<id>] -> the stable name; exit 2 for a kind outside the grammar or a missing id
  local kind="${1-}" raw="${2-}" id
  case "$kind" in
    shell) printf 'shell\n'; return 0 ;;
    arm|eindri|review|nornir) ;;
    *) printf 'error: unknown kind %s (one of: %s shell)\n' "$kind" "$HERDR_NAME_KINDS" >&2; return 2 ;;
  esac
  raw="${raw#"$kind":}"   # a name that already wears this kind is not wrapped twice
  id="$(herdr_name_clean "$raw")"
  [ -n "$id" ] || { printf 'error: %s needs an id (%s:<id>)\n' "$kind" "$kind" >&2; return 2; }
  printf '%s:%s\n' "$kind" "$id"
}

herdr_name_kind() {  # <name> -> arm|eindri|review|nornir|shell|legacy
  local n="${1-}" k
  [ "$n" = shell ] && { printf 'shell\n'; return 0; }
  for k in $HERDR_NAME_KINDS; do
    case "$n" in "$k":?*) printf '%s\n' "$k"; return 0 ;; esac
  done
  printf 'legacy\n'
}

herdr_name_id() {  # <name> -> the id inside it; a legacy name is returned whole
  local n="${1-}" k
  for k in $HERDR_NAME_KINDS; do
    case "$n" in "$k":?*) printf '%s\n' "${n#"$k":}"; return 0 ;; esac
  done
  printf '%s\n' "$n"
}

herdr_name_ok() {  # <name> -> 0 when it follows the grammar
  local n="${1-}"
  [ "$n" = shell ] && return 0
  [ "$(herdr_name_kind "$n")" != legacy ] || return 1
  [ "$(herdr_name_clean "$(herdr_name_id "$n")")" = "$(herdr_name_id "$n")" ]
}

# THE PANE LABEL AND THE AGENT NAME ARE ONE NAME. herdr keeps two: the pane's label (what the sidebar
# shows) and the agent's name (what `herdr agent list` prints and what a target resolves). A launcher that
# set only one left the other as the terminal title. Both are set, and a herdr that lacks a verb is not
# an error: the other one still lands. Returns 0 when at least one landed.
herdr_name_set() {  # <pane> <name>
  local pane="${1-}" name="${2-}" hb="${HERDR_BIN:-herdr}" ok=1
  [ -n "$pane" ] && [ -n "$name" ] || return 1
  command -v "$hb" >/dev/null 2>&1 || return 1
  timeout 15 "$hb" pane rename "$pane" "$name" >/dev/null 2>&1 && ok=0
  timeout 15 "$hb" agent rename "$pane" "$name" >/dev/null 2>&1 && ok=0
  return "$ok"
}

herdr_name_arm_seat() {  # -> the arm's name for this seat, `arm:<primary>`; exit 1 when the seat is unnamed
  local f="${YMIR_SEAT_FILE:-$HOME/.pi/agent/extensions/.ymir-seat}" p=""
  [ -r "$f" ] && p="$(sed -n 's/^primary=//p' "$f" | head -1)"
  [ -n "$p" ] || { printf 'error: no primary in %s — the arm is not named (bin/agents/seat-identity.sh --ensure)\n' "$f" >&2; return 1; }
  herdr_name arm "$p"
}

# run as a command
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -u
  case "${1-}" in
    make) shift; herdr_name "$@" ;;
    id) herdr_name_id "${2-}" ;;
    kind) herdr_name_kind "${2-}" ;;
    check) herdr_name_ok "${2-}" ;;
    set) herdr_name_set "${2-}" "${3-}" ;;
    arm-seat) herdr_name_arm_seat ;;
    -v|-V|--version) printf '1.0.0\n' ;;
    -h|--help|"") sed -n "2,36p" "$0" | sed 's/^# \{0,1\}//' ;;
    *) printf 'error: unknown verb %s\nhelp: herdr-names.sh --help\n' "$1" >&2; exit 2 ;;
  esac
fi
