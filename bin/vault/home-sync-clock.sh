#!/usr/bin/env bash
# home-sync-clock.sh — the home pulls and pushes itself, hourly, without a hand.
#
# WHY (the Allfather, 2026-11-12): *"are we pulling and pushing ymir home on updates in it?"* We were not.
# `nornir-job-git-sync.sh` runs at 00:00 in FETCH mode only, so the home's local commits never left this
# machine and the tree fell fifty to eighty commits behind the heart every day — every one of those
# reconciliations was done by hand, at night, in a race with another seat.
#
# What it does, one pass: pull (ff-only, union through the merge drivers), then push IF the tree is clean and
# ahead. It NEVER commits: a scratch file written seconds earlier must not travel (the staging discipline),
# and a dirty tree is REPORTED, not swept.
#
# THE HOME DOOR (plan 126): on a seat that writes through the heart, one pass is `home_door.py sync`
# (send the logs and the journal, refresh the backup) and the timer is every 5 minutes.
#
# Usage: home-sync-clock.sh [--dry-run] [--install-timer]
# Exit: 0 ok · 1 a fault (named) · 3 refused (dirty tree or a real conflict) · 75 GitHub did not answer, after the
# retries of bin/forge/github-reach-lib.sh: the pass is skipped, and its unit counts 75 as success.
case "${1-}" in
  -h|--help) sed -n '2,18p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
set -uo pipefail
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd "$SELF_DIR/../.." && pwd)"
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
# A fetch or push that meets an address that does not answer is tried again on a fresh resolve (2026-12-13)
# shellcheck source=bin/forge/github-reach-lib.sh
. "$ROOT/bin/forge/github-reach-lib.sh" 2>/dev/null || { github_call() { "$@"; }; GITHUB_RC_TEMPFAIL=75; }
H=""; declare -f ymir_home_root >/dev/null 2>&1 && ymir_home_root H 2>/dev/null
# The one resolver says where the home is (defaults-guard); a home it cannot name is a fault, never a guess.
[ -n "$H" ] || { printf 'home-sync-clock: the resolver (bin/vault/hoard-lib.sh) named no home\n' >&2; exit 1; }
HOME_DIR="$H"
DOOR_MODE="$(YMIR_HOME="$HOME_DIR" python3 "$SELF_DIR/home_door.py" mode 2>/dev/null || echo off)"
EVERY=60min; [ "$DOOR_MODE" = seat ] && EVERY=5min
DRY=0
for a in "$@"; do case "$a" in --install-timer) TIMER=1;; --dry-run) DRY=1;; esac; done
if [ "${TIMER:-0}" = 1 ]; then
  U="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"; mkdir -p "$U"
  printf '[Unit]\nDescription=home-sync-clock — pull, then push if clean and ahead\n\n[Service]\nType=oneshot\nWorkingDirectory=%s\nExecStart=/usr/bin/env bash %s/bin/vault/home-sync-clock.sh\nSuccessExitStatus=75\n' "$ROOT" "$ROOT" >"$U/home-sync-clock.service"
  printf '[Unit]\nDescription=home-sync-clock — every %s\n\n[Timer]\nOnBootSec=2min\nOnUnitActiveSec=%s\nAccuracySec=30s\nUnit=home-sync-clock.service\n\n[Install]\nWantedBy=timers.target\n' "$EVERY" "$EVERY" >"$U/home-sync-clock.timer"
  systemctl --user daemon-reload 2>/dev/null || true
  systemctl --user enable home-sync-clock.timer >/dev/null 2>&1 || true
  systemctl --user restart home-sync-clock.timer >/dev/null 2>&1 || true
  printf 'installed,home-sync-clock.timer,%s,%s\n' "$(systemctl --user is-active home-sync-clock.timer 2>/dev/null)" "$EVERY"
  exit 0
fi
[ -d "$HOME_DIR/.git" ] || { printf 'home-sync-clock: no home repo at %s\n' "$HOME_DIR" >&2; exit 1; }
# ── THE DRIVERS THAT LIVE IN GIT CONFIG ARE SEATED BY THE CLOCK (2026-11-20) ────────────────────────
# Git config does not travel with a clone, and this clock is the one thing that touches the home on
# every seat whether or not a hand ever runs a command there. `home-sync.sh setup` is idempotent and
# offline: it seats `merge.ours.driver` and the mail spine's clean filter
# (`filter.gna-redact` → hodd/bin/mail-redact.py, required). Until now both were seated by hand on
# one machine, so a fresh clone had the `.gitattributes` and no filter — and would have committed
# raw mail. This call is the mend; `home-sync.sh ship` then REFUSES a filtered path it cannot redact.
[ -f "$ROOT/bin/vault/home-sync.sh" ] && bash "$ROOT/bin/vault/home-sync.sh" setup >/dev/null 2>&1 || true
if [ "$DOOR_MODE" = seat ]; then
  [ "$DRY" = 1 ] && { printf 'would-sync,home-door\n'; exit 0; }
  YMIR_HOME="$HOME_DIR" exec python3 "$SELF_DIR/home_door.py" sync
fi
cd "$HOME_DIR" || exit 1
# THE HOME'S WRITER LOCK IS TAKEN FOR LOCAL WORK ONLY (plan 126, the judge's item on pull request 1042). The clock
# and the door take turns on the TREE — the records commit and the merge — and never on the network: an origin
# that hangs must not hold a seat's write behind it. So the lock is dropped for the fetch and the push.
lock_clock() {
  [ "$DOOR_MODE" = heart ] || return 0
  command -v flock >/dev/null 2>&1 || return 0
  exec 8>>"$(git rev-parse --absolute-git-dir)/ymir-home-door.lock"
  flock -w 120 8 || exit 1
}
unlock_clock() {
  [ "$DOOR_MODE" = heart ] || return 0
  flock -u 8 2>/dev/null || true
}
# THE RECORDS THE HOUSE WRITES ITSELF are committed by the clock; anything else holds it. The runes and the
# room files are append-only unions written by the arm on every cycle — they are not scratch, and leaving them
# uncommitted is what blocked every reconciliation for days.
# 2026-11-13: the comms logs (hodd/memory/comms/*.jsonl — the Telegram log and its kin) are written by the house on
# every message and merge by union like the runes. Left off this list, one dirty telegram.jsonl held the clock for
# every hour of a day, and the home fell behind the heart until a hand reconciled it.
# 2026-12-12: the heart held 16 dirty files for days, and EVERY one was a record the house writes on its own clock:
# the machine inventories (`running-inventory.sh`, `registries-refresh.sh` → hodd/machines/<host>/), the name and
# service registers (`name-registry.sh`, the tunnel refresh → hodd/identity/names.yaml, services.yaml), the mail
# spine's logs (gna-mail import → hodd/memory/mail/*.jsonl, redacted by the home's clean filter on `git add`), and
# the briefs the review seat and the dispatch write for each errand (hodd/data/<errand>/brief|prompt|context.md).
# They were committed by hand ("sync the uncommitted record by name") whenever someone noticed. They are records,
# never scratch, so the clock commits them BY NAME, as it commits the runes.
RECORDS='^(hodd/memory/runes_audit\.md|hodd/rooms/.*\.jsonl|hodd/memory/daily/.*\.md|hodd/memory/comms/.*\.jsonl|hodd/memory/mail/[^/]+\.jsonl|hodd/memory/well/.*\.jsonl|hodd/machines/[^/]+/[^/]+\.(yaml|md)|hodd/identity/(names|services)\.yaml|hodd/data/[^/]+/(brief|prompt|context)\.md|life/personal/me/todo\.md)$'
# a tracked record that changed, or a NEW record of the same kinds (a new errand's brief)
rec=$( { git status --porcelain | grep -v '^??' | awk '{print $2}'; git status --porcelain --untracked-files=all | sed -n 's/^?? //p'; } | grep -E "$RECORDS")
# The mail logs travel only through the redaction filter. If it is not seated (setup above failed), they are left
# for a hand: raw mail must never be committed.
if ! git config --get filter.gna-redact.clean >/dev/null 2>&1; then
  rec=$(printf '%s\n' "$rec" | grep -v '^hodd/memory/mail/')
fi
other=$(git status --porcelain | grep -v '^??' | awk '{print $2}' | grep -vE "$RECORDS")
if [ -n "$rec" ] && [ -z "$other" ] && [ "$DRY" = 0 ]; then
  lock_clock
  printf '%s\n' "$rec" | xargs -r git add -- 2>/dev/null
  git -c user.name="home-sync-clock" -c user.email="home-sync-clock@ymir" commit -q -m "records: what the house wrote itself (runes, rooms, logs, machine records, registers, errand briefs), by the clock" -m "Home-Clock: yes" -- $(printf '%s\n' "$rec" | tr '\n' ' ') 2>/dev/null || true
  unlock_clock
fi
# NETWORK, IN THE OPEN: no lock is held across the fetch or the push below.
github_call git fetch -q origin 2>/dev/null; rc=$?
if [ "$rc" = "$GITHUB_RC_TEMPFAIL" ]; then printf 'home-sync-clock: GitHub did not answer — skipped this pass\n' >&2; exit 75; fi
[ "$rc" = 0 ] || { printf 'home-sync-clock: fetch failed\n' >&2; exit 1; }
behind=$(git rev-list --count HEAD..origin/main 2>/dev/null)
if [ "${behind:-0}" -gt 0 ]; then
  if [ "$DRY" = 1 ]; then printf 'would-pull,%s\n' "$behind"; exit 0; fi
  # AN UNTRACKED FILE THE MERGE WOULD OVERWRITE IS MOVED ASIDE, NOT DELETED (2026-11-13). This collision
  # stopped the home three times in one night: a door had written a plans README at a shelf, the heart then
  # committed that same path, and every merge refused. The clock now moves the stray aside and retries —
  # Rule 11 kept to the letter: moved to state/untracked-premerge-<date>/, never deleted.
  tries=0
  lock_clock
  while :; do
    out="$(git merge --no-ff origin/main -m "merge: the heart's commits into the home (home-sync-clock)" 2>&1)" && break
    tries=$((tries+1))
    [ "$tries" -gt 6 ] && { git merge --abort >/dev/null 2>&1; printf 'refused,%s\n' "$(printf '%s' "$out" | grep -m1 .)" >&2; exit 3; }
    if printf '%s' "$out" | grep -q "would be overwritten"; then
      stash="state/untracked-premerge-$(date +%Y%m%d-%H%M%S)"
      printf '%s\n' "$out" | sed -n '/would be overwritten/,/^error/p' | grep -E "^	" | tr -d '\t' | while IFS= read -r f; do
        [ -f "$f" ] || continue
        mkdir -p "$stash/$(dirname "$f")"; mv "$f" "$stash/$f"
      done
      printf 'moved-aside,%s\n' "$stash"
      continue
    fi
    git merge --abort >/dev/null 2>&1
    printf 'refused,a real conflict — reconcile by hand\n' >&2; exit 3
  done
  unlock_clock
fi
# A record the house writes while the pass runs (the runes, a message log) is the next pass's commit, never a hold
# (2026-12-14: the heart's unit sat `failed` on two such files). A mail log with no redaction filter still holds.
dirty_paths() {
  if git config --get filter.gna-redact.clean >/dev/null 2>&1; then
    git status --porcelain | grep -v '^??' | awk '{print $2}' | grep -vE "$RECORDS"
  else
    git status --porcelain | grep -v '^??' | awk '{print $2}'
  fi
}
dirty=$(dirty_paths | grep -c .)
ahead=$(git rev-list --count origin/main..HEAD 2>/dev/null)
if [ "${dirty:-0}" -gt 0 ]; then
  HOLD_N="${HOME_SYNC_HOLD_N:-20}"
  first="$(dirty_paths | head -1)"
  if [ "${dirty:-0}" -gt "$HOLD_N" ]; then
    printf 'held,dirty=%s,threshold=%s,cause=too-many-uncommitted-files,path=%s\n' "$dirty" "$HOLD_N" "$first"
    if [ "$DRY" = 1 ]; then :; else
      marker="$HOME_DIR/state/.home-clock-held-notified"
      if [ ! -f "$marker" ]; then
        mkdir -p "$HOME_DIR/state" 2>/dev/null || true
        printf '%s %s\n' "$dirty" "$first" >"$marker" 2>/dev/null || true
        tell_cmd="${HOME_SYNC_ARM_TELL:-$ROOT/bin/voice/rodd-arm.sh}"
        if [ -x "$tell_cmd" ] || command -v "$tell_cmd" >/dev/null 2>&1; then
          "$tell_cmd" tell --from "script home-sync-clock" \
            "home-sync-clock held: $dirty uncommitted file(s), first: $first — bin/vault/home-sync.sh ship <msg> $first" >/dev/null 2>&1 || true
        fi
      fi
    fi
  else
    printf 'held,%s dirty file(s) and %s local commit(s) — the clock never commits a scratch file: %s\n' "$dirty" "$ahead" \
      "$(dirty_paths | head -3 | tr '\n' ' ')"
  fi
  exit 3
fi
[ -f "$HOME_DIR/state/.home-clock-held-notified" ] && rm -f "$HOME_DIR/state/.home-clock-held-notified" 2>/dev/null || true
if [ "${ahead:-0}" -gt 0 ]; then
  [ "$DRY" = 1 ] && { printf 'would-push,%s\n' "$ahead"; exit 0; }
  github_call git push origin main >/dev/null 2>&1; rc=$?
  if [ "$rc" = "$GITHUB_RC_TEMPFAIL" ]; then printf 'home-sync-clock: GitHub did not answer — skipped this pass\n' >&2; exit 75; fi
  [ "$rc" = 0 ] || { printf 'push raced, will retry next hour\n' >&2; exit 1; }
fi
printf 'home-sync-clock,pulled=%s,pushed=%s,left=%s\n' "${behind:-0}" "${ahead:-0}" "$(git rev-list --count origin/main..HEAD)"
