#!/usr/bin/env bash
# forge-lib.sh — put the forge dispatcher on PATH, for a home that names a second forge.
#
#   . bin/forge/forge-lib.sh      # sourced by every PR door; `gh` then answers per repository
#
# A home with no forges file changes nothing. The dispatcher is placed AFTER every smith shim on PATH and
# before the first real gh, so a smith's refusals are judged first on both forges.
# blocking-door: library — sourced, never run
forge_path() {
  local lib home file d real out="" added=0
  local -a dirs
  lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  file="${YMIR_FORGES_FILE:-}"
  if [ -z "$file" ]; then
    home="${YMIR_HOME:-}"
    [ -n "$home" ] || home="$(head -1 "${XDG_CONFIG_HOME:-$HOME/.config}/ymir/home" 2>/dev/null)"
    file="${home:-$HOME/Documents/ymirhome}/config/forges.yaml"
  fi
  [ -e "$file" ] || return 0
  case ":${PATH:-}:" in *"/bin/forge/forge-bin:"*) return 0 ;; esac
  IFS=: read -ra dirs <<<"${PATH:-}"
  for d in "${dirs[@]}"; do
    if [ "$added" = 0 ] && [ -n "$d" ] && [ -x "$d/gh" ]; then
      real="$(readlink -f "$d/gh" 2>/dev/null)"
      case "$real" in
        */bin/forge/smith-gh|*/bin/forge/smith-bin/gh) ;;
        *) out="${out:+$out:}$lib/forge-bin"; added=1 ;;
      esac
    fi
    out="${out:+$out:}$d"
  done
  [ "$added" = 1 ] || out="${out:+$out:}$lib/forge-bin"
  export PATH="$out"
  hash -r 2>/dev/null || true
}
forge_path
