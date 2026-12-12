#!/usr/bin/env bash
# readme-claims.sh — the user-facing documents must not claim what the tree does not hold.
exec python3 "$(dirname "${BASH_SOURCE[0]}")/readme-claims.py" "$@"
