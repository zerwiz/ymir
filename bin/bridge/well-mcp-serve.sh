#!/usr/bin/env bash
# well-mcp-serve.sh — run the well's MCP door with one resting embedding model, on the engine's own interpreter.
#
# The unit `well-mcp` runs `mcp-proxy -- <this> --db <the well>`. This finds the interpreter that owns the
# engine (the ONE resolver: `mimir-bridge.sh --python`) and runs `well-mcp-serve.py` on it. Where that cannot
# run (no engine under that interpreter), it runs the engine's plain `engram-mcp` instead, so the door is never
# lost to the lean round (plan 409 §5). Every argument goes through unchanged.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'well-mcp-serve.sh — run the well'"'"'s MCP door with one resting embedding model, on the engine'"'"'s own interpreter.'; exit 0 ;; esac; fi
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
py="$(bash "$HERE/mimir-bridge.sh" --python 2>/dev/null)"
if [ -n "$py" ] && "$py" -c 'import engram.mcp_server' >/dev/null 2>&1; then
  exec "$py" "$HERE/well-mcp-serve.py" "$@"
fi
plain="$(command -v engram-mcp 2>/dev/null || true)"
[ -n "$plain" ] || plain="$HOME/.local/bin/engram-mcp"
printf 'well-mcp-serve: the engine does not import under %s; running the plain engram-mcp\n' "${py:-no interpreter}" >&2
exec "$plain" "$@"
