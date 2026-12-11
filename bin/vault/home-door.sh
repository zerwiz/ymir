#!/usr/bin/env bash
# home-door.sh — the shim to the home door (bin/vault/home_door.py); --help lists the verbs.
exec python3 "$(dirname "$(readlink -f "$0")")/home_door.py" "$@"
