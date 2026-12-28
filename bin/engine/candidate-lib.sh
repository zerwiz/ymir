#!/usr/bin/env bash
# candidate-lib.sh — which branch the pinned runtime follows: the RULES/59 candidate marker, then
# YMIR_RUNTIME_BRANCH, then main (plan 434). One resolver, sourced by every reader of the pin's branch.
#
# The marker is <state>/runtime-candidate, key=value lines, machine-local (state/ is not tracked):
#   branch= head= by= at= plan= pr= repo= from= app=   and gone=<when> once its branch has left origin.
# An app candidate (app=<id>) is followed by candidate-follow.sh for that app; the Ymir pin ignores it and stays on main.
# A branch that was cleared (merged) is listed in <state>/runtime-candidate.cleared, so a long-lived
# process that still carries the old YMIR_RUNTIME_BRANCH in its environment is not led back onto it.
#
# Source-safe: defines functions only. Callers source <home>/config/runtime.env first, when they have one.

_CAND_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

candidate_state_dir() {  # <var>
  local _d="${YMIR_STATE_DIR:-}" _h=""
  if [ -z "$_d" ]; then
    if ! declare -f ymir_home_root >/dev/null 2>&1; then
      [ -r "$_CAND_LIB_DIR/../vault/hoard-lib.sh" ] && . "$_CAND_LIB_DIR/../vault/hoard-lib.sh" 2>/dev/null
    fi
    declare -f ymir_home_root >/dev/null 2>&1 && ymir_home_root _h 2>/dev/null
    [ -n "$_h" ] || _h="${YMIR_HOME:-}"
    _d="${_h:+$_h/state}"
  fi
  printf -v "$1" '%s' "$_d"
}

candidate_field() {  # <var> <key> — one field of the marker, empty when there is none
  local _cf_dir="" _cf_val=""
  candidate_state_dir _cf_dir
  [ -n "$_cf_dir" ] && [ -r "$_cf_dir/runtime-candidate" ] \
    && _cf_val="$(sed -n "s/^$2=//p" "$_cf_dir/runtime-candidate" 2>/dev/null | head -1)"
  printf -v "$1" '%s' "$_cf_val"
}

candidate_marked() {  # <var> — the branch of a Ymir candidate marker that still counts (not gone, not an app candidate), else empty
  local _cm_b="" _cm_g="" _cm_a=""
  candidate_field _cm_b branch
  candidate_field _cm_g gone
  candidate_field _cm_a app
  [ -z "$_cm_g" ] && [ -z "$_cm_a" ] || _cm_b=""
  printf -v "$1" '%s' "$_cm_b"
}

candidate_configured() {  # <var> — YMIR_RUNTIME_BRANCH unless that branch was cleared, else main
  local _cc_b="${YMIR_RUNTIME_BRANCH:-main}" _cc_dir=""
  candidate_state_dir _cc_dir
  if [ "$_cc_b" != main ] && [ -n "$_cc_dir" ] && [ -r "$_cc_dir/runtime-candidate.cleared" ] \
     && awk -F'\t' -v b="$_cc_b" '$1 == b { found = 1 } END { exit !found }' "$_cc_dir/runtime-candidate.cleared"; then
    _cc_b=main
  fi
  printf -v "$1" '%s' "$_cc_b"
}

candidate_branch() {  # <var> — no network: the marker, then the configured branch
  local _cb_b=""
  candidate_marked _cb_b
  [ -n "$_cb_b" ] || candidate_configured _cb_b
  printf -v "$1" '%s' "$_cb_b"
}

candidate_on_origin() {  # <checkout> <branch> — 0 there · 2 gone · anything else: origin did not answer
  git -C "$1" ls-remote --exit-code --heads origin "refs/heads/$2" >/dev/null 2>&1
}

candidate_branch_online() {  # <var> <checkout> — as candidate_branch, but a marker whose branch is gone is passed over
  local _co_b="" _co_rc=0
  candidate_marked _co_b
  if [ -n "$_co_b" ]; then
    candidate_on_origin "$2" "$_co_b" || _co_rc=$?
    [ "$_co_rc" != 2 ] || _co_b=""
  fi
  [ -n "$_co_b" ] || candidate_configured _co_b
  printf -v "$1" '%s' "$_co_b"
}

candidate_words() {  # <var> <branch> — why the pin follows <branch>, for a report
  local _cw_m="" _cw_p="" _cw_w=""
  candidate_marked _cw_m
  if [ -n "$_cw_m" ] && [ "$_cw_m" = "$2" ]; then
    candidate_field _cw_p plan
    _cw_w="on the candidate $2${_cw_p:+ for plan $_cw_p}"
  elif [ "$2" = main ]; then _cw_w="main"
  else _cw_w="YMIR_RUNTIME_BRANCH names $2"
  fi
  printf -v "$1" '%s' "$_cw_w"
}
