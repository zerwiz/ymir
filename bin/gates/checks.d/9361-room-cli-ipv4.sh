#!/usr/bin/env bash
# room-cli-ipv4 — Ymir's room-cli call reaches Cloudroom IPv4 first, keeping the operator's NODE_OPTIONS (P-0090).
gate room-cli-ipv4 "room-cli is called with --dns-result-order=ipv4first and the operator's NODE_OPTIONS" \
     python3 "$ROOT/bin/records/tests/test_room_cli_env.py"
