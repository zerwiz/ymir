#!/usr/bin/env bash
# seal-hold-lib.sh — the one reader of state/.seal-hold (plan 439): a hold carries a reason, an owner and an expiry.
# A plain one-line hold (the old shape) still holds; an expiry that has passed no longer stops a merge, and the head
# names it as expired. Source-safe: defines functions only.
#
#   seal_hold_info <file>   → "<active|expired|absent>|<reason>|<owner>|<expires>" (always 0)
#   seal_hold_reason <file> → prints the reason and returns 0 when the hold is active; 1 when absent or expired
seal_hold_info() {
  local f="${1-}" raw reason="" owner="" expires="" exp_epoch now
  [ -f "$f" ] || { printf 'absent|||'; return 0; }
  raw="$(cat "$f" 2>/dev/null || true)"
  if printf '%s\n' "$raw" | grep -qE '^[A-Za-z_][A-Za-z0-9_-]*='; then
    reason="$(printf '%s\n' "$raw" | sed -n 's/^reason=//p' | head -1)"
    owner="$(printf '%s\n' "$raw" | sed -n 's/^owner=//p' | head -1)"
    expires="$(printf '%s\n' "$raw" | sed -n 's/^expires=//p' | head -1)"
    [ -n "$reason" ] || reason="$(printf '%s\n' "$raw" | grep -vE '^[A-Za-z_][A-Za-z0-9_-]*=' | head -1)"
  else
    reason="$(printf '%s' "$raw" | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
  fi
  if [ -n "$expires" ]; then
    case "$expires" in never|none|"") ;; *)
      now="$(date +%s)"
      if exp_epoch="$(date -u -d "$expires" +%s 2>/dev/null)"; then
        :
      else
        case "$expires" in ''|*[!0-9]*) exp_epoch="" ;; *) exp_epoch="$expires" ;; esac
      fi
      if [ -n "$exp_epoch" ] && [ "$now" -ge "$exp_epoch" ]; then
        printf 'expired|%s|%s|%s' "${reason:-the hold has no reason}" "${owner:-unknown}" "$expires"; return 0
      fi ;;
    esac
  fi
  printf 'active|%s|%s|%s' "${reason:-held}" "${owner:-unknown}" "${expires:-none}"
}

seal_hold_reason() {
  local info
  info="$(seal_hold_info "${1-}")"
  [ "${info%%|*}" = active ] || return 1
  printf '%s' "$info" | cut -d'|' -f2
}
