#!/usr/bin/env bash
# canary.test.sh — the canary's shim (bin/canary/canary.py) and, where the plane is installed, the canary's own suite.
# The canary moved into the plane (zerwiz/ymir-plane, apps/canary) with its history; Ymir keeps the shim and the
# install. A seat without the plane or without `mix` prints SKIP for that half and passes.
#
#   bash .agents/tests/canary.test.sh
# Exit: 0 passed or skipped · 1 a check failed.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fail=0

# 1 · with no plane, the shim refuses by name and points at the install
nohome="$(mktemp -d)"; trap 'rm -rf "$nohome"' EXIT
out="$(env -u YMIR_APP_YMIR_PLANE_DIR YMIR_APPS_HOME="$nohome" python3 -I "$ROOT/bin/canary/canary.py" where 2>&1)"; rc=$?
if [ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'apps.sh install ymir-plane'; then echo "ok   no plane — the shim names the install"
else echo "FAIL no plane — the shim answered $rc: $out"; fail=1; fi

# 2 · a developer's checkout is found through the resolver
mkdir -p "$nohome/plane/apps/canary"; : > "$nohome/plane/apps/canary/mix.exs"; : > "$nohome/plane/app.yaml"
out="$(YMIR_APP_YMIR_PLANE_DIR="$nohome/plane" python3 -I "$ROOT/bin/canary/canary.py" where 2>&1)"
if [ "$out" = "$nohome/plane/apps/canary" ]; then echo "ok   a dev checkout — the shim finds its apps/canary"
else echo "FAIL a dev checkout — the shim answered: $out"; fail=1; fi

# 3 · the canary's own suite, where it is installed and Elixir is here
where="$(python3 -I "$ROOT/bin/canary/canary.py" where 2>/dev/null)" || where=""
if [ -z "$where" ]; then echo "SKIP the canary's suite — the plane is not installed here (bin/apps/apps.sh install ymir-plane)"
elif ! command -v mix >/dev/null 2>&1; then echo "SKIP the canary's suite — no mix on this machine (bin/engine/prereq-ensure.sh elixir)"
else (cd "$where" && YMIR_CANARY_ROOT="$ROOT" MIX_ENV=test mix test) || fail=1; fi
exit "$fail"
