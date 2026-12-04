#!/usr/bin/env bash
# harness-kind.sh — which adapter seats a worker kind, when the kind's name is the operator's own.
#
# The built-in kinds (pi, opencode, claude) are named in the code. A kind whose name is private (a product of the
# operator's, a client's tool) is NEVER written in this public tree (RULES/04): the home names it, in one line of
# `config/harness-kinds`, and maps it to a public adapter that knows how to seat that family of program.
#
#   # <kind> <adapter> <program> <env-prefix> <config-folder> [install hint…]
#   mykind sdk-tui mykind MYSDK mysdk run scripts/install.sh from its SDK checkout
#
#   kind           what `eindri-start.sh --kind <kind>` and herdr-run take
#   adapter        the public adapter: `sdk-tui` (bin/seat/sdk-tui-launcher.sh) is the one built
#   program        the program to run, resolved by PATH (never a path written here)
#   env-prefix     the prefix of the program's own variables (<prefix>_EXTENSIONS_DIRS, <prefix>_CONFIG_DIR)
#   config-folder  its folder under $XDG_CONFIG_HOME (or ~/.config), where it keeps permissions.json
#   install hint   what to tell the operator when the program is absent
#
# Usage:
#   harness-kind.sh resolve <kind>     kind<TAB>adapter<TAB>program<TAB>env-prefix<TAB>config-folder<TAB>hint
#                                      (a built-in kind answers itself as its own adapter); exit 1 for an unknown kind
#   harness-kind.sh adapter <kind>     the adapter alone
#   harness-kind.sh list               every kind: the built-ins, then the home's
#   harness-kind.sh comms              the process names the home's kinds run as (for the census)
#
# Env: YMIR_HARNESS_KINDS names the file (tests); else <settings>/harness-kinds from bin/vault/hoard-lib.sh.
# Exit: 0 ok · 1 unknown kind · 2 usage.

# card:
#   id: harness-kind
#   does: say which adapter seats a worker kind, including kinds the home names privately
#   when: is this worker kind known; which adapter seats it
#   run: bin/seat/harness-kind.sh resolve <kind>
#   effect: read
#   test: bin/agents/tests/test_sdk_tui_kind.sh
#   reason: no door mapped a private kind name to a public adapter; the name cannot live in the public tree
# end card
set -u
VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
BUILTIN="pi pi-signed opencode claude"

kinds_file() {
  if [ -n "${YMIR_HARNESS_KINDS:-}" ]; then printf '%s\n' "$YMIR_HARNESS_KINDS"; return; fi
  local lib s=""
  for lib in "$SCRIPT_DIR/../vault/hoard-lib.sh"; do
    [ -r "$lib" ] && { . "$lib"; hoard_settings_dir s 2>/dev/null || true; }
  done
  [ -n "$s" ] && printf '%s/harness-kinds\n' "$s"
}

rows() {  # every row of the home's file, tab-separated, comments and blanks dropped
  local f; f="$(kinds_file)"
  [ -n "$f" ] && [ -r "$f" ] || return 0
  awk '/^[[:space:]]*(#|$)/ {next}
       { hint=""; for (i=6; i<=NF; i++) hint = hint (i>6?" ":"") $i
         printf "%s\t%s\t%s\t%s\t%s\t%s\n", $1, $2, $3, $4, $5, hint }' "$f"
}

cmd=$1; shift
case "$cmd" in
  resolve|adapter)
    [ $# -eq 1 ] && [ -n "$1" ] || { printf 'usage: harness-kind.sh %s <kind>\n' "$cmd" >&2; exit 2; }
    k=$1
    for b in $BUILTIN; do
      if [ "$k" = "$b" ]; then
        [ "$cmd" = adapter ] && printf '%s\n' "$k" || printf '%s\t%s\t%s\t\t\t\n' "$k" "$k" "$k"
        exit 0
      fi
    done
    row="$(rows | awk -F'\t' -v k="$k" '$1 == k {print; exit}')"
    if [ -z "$row" ]; then
      printf 'error: no worker kind %s (built in: %s; the home names its own in config/harness-kinds)\n' "$k" "$BUILTIN" >&2
      exit 1
    fi
    if [ "$cmd" = adapter ]; then printf '%s\n' "$(printf '%s' "$row" | cut -f2)"; else printf '%s\n' "$row"; fi ;;
  list)
    for b in $BUILTIN; do printf '%s\t%s\n' "$b" "$b"; done
    rows | cut -f1,2 ;;
  comms)
    rows | while IFS=$'\t' read -r _k _a prog _p _c _h; do
      [ -n "$prog" ] || continue
      printf '%s\n' "$(basename "$prog")"
      # a launcher that execs another program runs under that program's name
      real="$(command -v "$prog" 2>/dev/null || true)"
      if [ -n "$real" ] && [ -r "$real" ] && head -c 2 "$real" 2>/dev/null | grep -q '#!'; then
        sed -n 's/^[[:space:]]*exec[[:space:]]\{1,\}"\{0,1\}\$(dirname "\$0")\/\([A-Za-z0-9._-]*\)".*/\1/p' "$real" | head -1
      fi
    done | awk 'NF && !seen[$0]++' ;;
  *) printf 'error: unknown action %s\nhelp: bin/seat/harness-kind.sh --help\n' "$cmd" >&2; exit 2 ;;
esac
