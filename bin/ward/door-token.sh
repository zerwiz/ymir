#!/usr/bin/env bash
exec python3 "$(dirname "$(readlink -f "$0")")/door_ward.py" "$@"
