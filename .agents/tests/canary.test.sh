#!/usr/bin/env bash
# canary.test.sh — the canary's own ExUnit suite (systems/canary), run where Elixir is installed.
# A seat without `mix` prints SKIP and passes: the canary is only raised where Elixir is (fleet-ensure.sh).
#
#   bash .agents/tests/canary.test.sh
# Exit: 0 passed or skipped · 1 a test failed.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if ! command -v mix >/dev/null 2>&1; then
  echo "SKIP canary.test.sh — no mix on this machine (bin/engine/prereq-ensure.sh elixir installs it)"
  exit 0
fi
cd "$ROOT/systems/canary" || { echo "FAIL no systems/canary"; exit 1; }
MIX_ENV=test mix test
