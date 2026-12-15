#!/usr/bin/env bash
# vexa-lib.sh — what the Vexa scripts share: the one Go address and the one reader of Vexa's .env.
# Source-safe: sets one variable and defines functions.
#
# OPENCODE_GO_ANTHROPIC_URL  the OpenCode Go plan's Anthropic-compatible door; its one default is here.
VEXA_GO_URL="${OPENCODE_GO_ANTHROPIC_URL:-https://opencode.ai/inference/go/anthropic}"
VEXA_GO_URL="${VEXA_GO_URL%/}"

vexa_env() {  # <KEY> <.env file> — the value Vexa's own .env holds, or nothing
  sed -n "s/^$1=//p" "$2" | head -1 | sed -E 's/[[:space:]]+#.*$//; s/[[:space:]]+$//'
}

vexa_port() {  # <KEY> <.env file> — one of Vexa's ports; it is read, never assumed
  local v; v="$(vexa_env "$1" "$2")"
  case "$v" in
    ''|*[!0-9]*) echo "vexa: $1 is missing from Vexa's .env (deploy/compose/.env); copy it from Vexa's .env.example" >&2; return 1 ;;
  esac
  printf '%s\n' "$v"
}
