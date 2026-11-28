#!/usr/bin/env bash
# permissions.sh — read the one permission-settings file (plan 394). Behaviour and help: permissions.py.
#
#   permissions.sh path | check | get <key> | effective [--project ID] | explain <agent> [--on ROLE] [--project ID]
#
# Exit: 0 answered · 1 invalid file · 2 usage · 3 no file, or the key is not set.
set -u
HERE="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 "$HERE/permissions.py" "$@"
