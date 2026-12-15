#!/usr/bin/env bash
# shellcheck shell=bash
# hodd-lib.sh — the hoard's values into a shell's VARIABLES, never onto its output (P-0105).
#
#   . bin/vault/hodd-lib.sh
#   hodd_read VAR KEY [FILE]     # one value into VAR (not exported); 1 when it is not there
#   hodd_text VAR [FILE]         # the `export KEY=value` lines into VAR
#   hodd_load [FILE] [KEY…]      # export every entry, or the named ones, into this shell
#
# FILE defaults to secrets/platform.env. Each goes by way of a 0600 file that is removed at
# once; the door itself (`hodd.sh`) refuses to print. Tracing (`set -x`) is off while a
# value is in hand, so a traced script does not write it to its log.

_HODD_DOOR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/hodd.sh"

_hodd_quiet() { case $- in *x*) _HODD_XTRACE=1; set +x ;; *) _HODD_XTRACE=0 ;; esac; }
_hodd_loud() { [ "${_HODD_XTRACE:-0}" = 1 ] && set -x; return 0; }

hodd_read() {
  { _hodd_quiet; } 2>/dev/null
  local _ht _hrc=1
  printf -v "$1" '%s' ""
  if _ht="$(mktemp)"; then
    if bash "$_HODD_DOOR" get "${3:-secrets/platform.env}" "$2" --out "$_ht"; then
      printf -v "$1" '%s' "$(cat "$_ht")"; _hrc=0
    fi
    rm -f "$_ht"
  fi
  _hodd_loud; return "$_hrc"
}

hodd_text() {
  { _hodd_quiet; } 2>/dev/null
  local _ht _hrc=1
  printf -v "$1" '%s' ""
  if _ht="$(mktemp)"; then
    if bash "$_HODD_DOOR" emit "${2:-secrets/platform.env}" --out "$_ht"; then
      printf -v "$1" '%s' "$(cat "$_ht")"; _hrc=0
    fi
    rm -f "$_ht"
  fi
  _hodd_loud; return "$_hrc"
}

hodd_load() {
  { _hodd_quiet; } 2>/dev/null
  local _hf="${1:-secrets/platform.env}" _ht _hrc=1 _honly
  [ $# -gt 0 ] && shift
  _honly="$(IFS=,; printf '%s' "$*")"
  if _ht="$(mktemp)"; then
    if bash "$_HODD_DOOR" emit "$_hf" --out "$_ht" ${_honly:+--only "$_honly"}; then
      # shellcheck disable=SC1090
      . "$_ht"; _hrc=0
    fi
    rm -f "$_ht"
  fi
  _hodd_loud; return "$_hrc"
}
