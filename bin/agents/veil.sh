#!/usr/bin/env bash
# veil.sh — the Veil's road to the arm: every report and finding carries an id, and the arm holder
# says it RECEIVED it (plan 350, part B, the section appended 2026-11-22).
#
# The Allfather's word: "An arm holder must always reassure that he will get the work done —
# received — so he can know what's going on and if it was a correct build. We have had problems
# with the queue building up and the arm holder never receiving the incoming."
#
#   veil.sh send [--from <who>] [--kind report|finding|steer] [--reply-to <tell target>] [--queued] "<text>"
#                                   hand a report to the arm holder with a fresh id (printed)
#   veil.sh steer --to <agent> [--from <who>] "<line>"
#                                   the holder steers an agent (a pane, an errand, hermes:<session>); the
#                                   line carries an id the agent answers with `veil.sh received <id>`
#   veil.sh received <id> [--by <who>] ["<note>"]     the holder: I have it (within 2 minutes)
#   veil.sh accepted <id> [--by <who>] ["<note>"]     the holder: the build is right
#   veil.sh rework   <id> [--by <who>] "<why>"        the holder: the build goes back
#   veil.sh drained <id>…            what the holder's drain calls when it acks wakes carrying these ids: RECEIVED
#                                    (never ACCEPTED), the landing duty kept, no pane typed into
#   veil.sh status <id>              one row: the item and where it stands
#   veil.sh wait <id> [--timeout S]  block until RECEIVED (exit 0) or the timeout (exit 4)
#   veil.sh pending [--json]         every item not yet RECEIVED, oldest first, with its age
#   veil.sh sweep [--dry-run]        resend unreceived items into the holder's pane after VEIL_RECEIPT_S (into the
#                                    arm's own queue when the pane does not take it), settle the ones whose PR is
#                                    already merged (or closed with no landing duty left), and mark the ones past
#                                    VEIL_RED_S red (the trouble panel's `receipts`). An item no road could carry
#                                    (pane tries spent, the arm still refusing, VEIL_GIVE_UP_S old) or a steer to a
#                                    pane that is gone ends UNDELIVERABLE with its reason: not sent again, not red.
#                                    A report older than VEIL_STALE_S (48h), or whose PRs are all merged or closed, is
#                                    never resent or alarmed again; it stays pending. Exit 0 even with red items.
#   veil.sh owed [--check|--read-only] [--json]
#                                    every receipted report whose work no pull request carries yet (plan 410 A1):
#                                    a RECEIVED is not landed. --check asks GitHub again and closes the landed ones
#   veil.sh landed <id> <pr-url>     close an owed item by hand; GitHub must say the PR is OPEN or MERGED
#   veil.sh --self-test              prove the contract against temporary doors
#
# A RECEIPT IS NOT LANDED (plan 410 A1, 2026-12-11). When `received` or `accepted` answers a report from
# `agent <errand>` whose record (the `## Record` of its report) names commits on no remote, a refused push, or a
# branch no pull request carries, the item stays open as OWED: PUSH until a PR exists. The answer says so in the
# same breath, with the command that lands it (bin/forge/gather.sh <errand>); the session head shows owed pushes
# first. The reading is bin/forge/landing_owed.py; VEIL_REPORT_STATE names the reports' state dir (default: the
# dir above the ledger).
#
# SETTLED IS NOT RECEIVED (2026-12-13). A report about a pull request that is already MERGED asks nothing of the
# holder: the sweep closes it with a `settled` event naming the PR and its state, and the stage reads SETTLED, never
# RECEIVED. A CLOSED, unmerged PR lands nothing, so it settles only when no landing duty stands behind the report
# (`bin/forge/landing_owed.py` finds nothing to land: a scout/review errand, or a branch another OPEN or MERGED PR
# carries); otherwise the report stays UNRECEIVED and keeps waiting for a receipt. Only a PR URL in the text or a
# review errand's own name (`agent pr-<owner>--<repo>-<n>-review`) counts; an OPEN or unread PR is live work and
# stays owed. VEIL_SETTLE=off turns it off. ONE GITHUB QUESTION PER PR PER VEIL_SETTLE_EVERY_S (600): the state
# is kept in <state>/settle-asked.json beside the landing decision it produced, so a closed, unlanded report that
# stays pending costs GitHub nothing on the sweeps that follow — asking again on every sweep was the finding.
#
# THE ROADS. `send` hands the line to the arm (bin/voice/rodd-arm.sh tell, class report). When the arm
# refuses (no arm is held) the line goes at once to the holder's herdr pane (bin/agents/eindri-notify.sh,
# the house's pane road to the lock owner). `--queued` records the id only: the caller has already
# queued its own wake (the acclaim does), so the queue is not written twice. An answer (received,
# accepted, rework) is carried back to the sender when the item names --reply-to, through
# bin/agents/tell.sh (a pane, an errand, `arm`, or `hermes:<session>`), so a Hermes agent hears its
# RECEIVED on the same road a pane does. A Hermes session whose gateway is not listening is reached
# through its own command line (`hermes --resume <session> -z`; VEIL_HERMES_CLI names the binary).
#
# THE LEDGER is <state>/veil/ledger.jsonl, one JSON event per line, appended under a lock and never
# rewritten (RULES/06). An item's state is the fold of its events.
#
# Env: VEIL_RECEIPT_S (120) · VEIL_RED_S (600) · VEIL_GIVE_UP_S (86400) · VEIL_STALE_S (172800) · VEIL_SETTLE (on) · VEIL_STATE (default <state>/veil) ·
#      VEIL_TELL_DOOR · VEIL_PANE_DOOR · VEIL_REPLY_DOOR (the three roads; tests point them elsewhere).
# Exit: 0 ok · 1 the road failed · 2 usage · 3 no such item (owed: something is owed) · 4 wait timed out.

# card:
#   id: veil
#   name: Veil
#   does: give a report an id and say it was received, accepted or sent back
#   when: acknowledge a report; receipt for a message; reports not yet received; owed push; receipted but not landed
#   run: bin/agents/veil.sh pending
#   effect: read, write
#   test: bin/agents/tests/test_veil.sh
# end card
set -u
# the gh this door calls reaches whichever forge serves the repository (bin/forge/forge-lib.sh)
_fl="$(dirname "${BASH_SOURCE[0]}")/../forge/forge-lib.sh"; [ -r "$_fl" ] && . "$_fl"
VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
case "${1:-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|'') sed -n '2,67p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  --self-test|self-test) exec bash "$ROOT/bin/agents/tests/test_veil.sh" ;;
esac
if [ -z "${VEIL_STATE:-}" ]; then
  # The ledger lives with the ARM, never in a worker's private seat state: a seat's override that is only
  # its machine-state dir is ignored (the same rule as eindri_helm_state), or the holder could never find
  # the id it is asked to answer (measured on the first live send, 2026-11-22).
  _ov="${BROKK_STATE_OVERRIDE:-}"
  [ -n "$_ov" ] && [ "$_ov" = "${BROKK_MACHINE_STATE_DIR:-}" ] && _ov=""
  _st="${BROKK_HELM_STATE:-${_ov:-${YMIR_STATE_DIR:-}}}"
  if [ -z "$_st" ]; then
    # shellcheck disable=SC1091
    . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null && hoard_state_dir _st 2>/dev/null
  fi
  [ -n "${_st:-}" ] || { printf 'veil: the state dir did not resolve\nhelp: set YMIR_STATE_DIR or VEIL_STATE\n' >&2; exit 1; }
  VEIL_STATE="$_st/veil"
fi
export VEIL_STATE
export VEIL_TELL_DOOR="${VEIL_TELL_DOOR:-$ROOT/bin/voice/rodd-arm.sh}"
export VEIL_PANE_DOOR="${VEIL_PANE_DOOR:-$ROOT/bin/agents/eindri-notify.sh}"
export VEIL_REPLY_DOOR="${VEIL_REPLY_DOOR:-$ROOT/bin/agents/tell.sh}"
exec python3 "$SCRIPT_DIR/veil.py" "$@"
