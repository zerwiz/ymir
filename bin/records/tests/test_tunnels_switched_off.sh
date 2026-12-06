#!/usr/bin/env bash
# test_tunnels_switched_off.sh — a surface switched off at the desk is OFF, not failing (2026-12-06).
# Fenced: a temp home with a two-surface registry and a desk service list, a temp switch dir, fake curl and
# getent, a temp cloudflared dir naming both hosts. Nothing real is read or reached.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail=0; ok(){ printf 'ok    %s\n' "$1"; }; bad(){ printf 'FAIL  %s\n' "$1"; fail=1; }
mkdir -p "$TMP/home/hodd/identity" "$TMP/home/config/gimle" "$TMP/cf" "$TMP/bin" "$TMP/sw"
cat >"$TMP/home/hodd/identity/services.yaml" <<'Y'
services:
  - { id: board, public_url: https://board.example.test }
  - { id: portal, public_url: https://portal.example.test }
Y
printf 'services:\n  - { name: board, label: Board, url: https://board.example.test }\n' >"$TMP/home/config/gimle/services.yaml"
printf 'ingress:\n  - hostname: board.example.test\n  - hostname: portal.example.test\n' >"$TMP/cf/config.yml"
printf '#!/bin/sh\ncase "$*" in *board*) printf 502;; *) printf 200;; esac\n' >"$TMP/bin/curl"
printf '#!/bin/sh\nexit 0\n' >"$TMP/bin/getent"; chmod +x "$TMP/bin/"*
run(){ env PATH="$TMP/bin:$PATH" YMIR_HOME="$TMP/home" CLOUDFLARED_DIR="$TMP/cf" GIMLE_SWITCH_DIR="$TMP/sw" \
  bash "$ROOT/bin/records/gimle-tunnels-check.sh" --quiet; }

out="$(run)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q '1 up · 1 failing' && ok "a down board that is ON fails ($out)" || bad "on: rc=$rc $out"
touch "$TMP/sw/board"
out="$(run)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q '1 up · 0 failing · 1 switched off' && ok "switched off it is OFF, not failing ($out)" || bad "off: rc=$rc $out"
exit "$fail"
