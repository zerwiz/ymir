#!/usr/bin/env bash
# wake-drain-check.sh — the drain presents before it consumes (plan 425's guard; the plan does not close without it).
#
# Runs the drain against a throwaway state dir (the real queue, ledger and Runes are never read or written) and goes
# red when:
#   (a) one whole + one long wake, drain, ack --all-read: the long (truncated) wake is gone from the queue
#   (b) an acked wake cannot be re-printed whole by drain --id <id> (the ledger did not keep it)
#   (c) a missing queue file is read as "0 pending" instead of reported
#   (d) start shows 8 of 31 wakes, and a bare ack or ack --all-read after it drops one it did not show
#   and the plan's own tests: an unknown id is acked (2), --force writes no runes line (4), a batch of 50 loses a wake (5)
#
#   bin/gates/checks/wake-drain-check.sh                 # the drain in this tree
#   WAKE_DRAIN=<path> bin/gates/checks/wake-drain-check.sh   # another drain (how the guard is proven against old code)
# Exit: 0 every case holds · 1 a case failed
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'wake-drain-check.sh — the drain presents before it consumes (plan 425 guard).'; exit 0 ;; esac; fi
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
D="${WAKE_DRAIN:-$ROOT/bin/time/saga-wake-drain.sh}"
T="$(mktemp -d "${TMPDIR:-/tmp}/wake-drain-check.XXXXXX")"
trap 'rm -rf "$T"' EXIT
H="$T/fixture-home"; S="$T/state"; M="$T/machine"; mkdir -p "$S" "$M" "$H/hodd/memory"
Q="$S/.wake-queue"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }
drain() {
  env -i PATH="$PATH" HOME="$T" XDG_STATE_HOME="$T/xdg" YMIR_HOME="$H" BROKK_STATE_OVERRIDE="$S" \
    BROKK_MACHINE_STATE_DIR="$M" BROKK_RUNES_FILE="$H/hodd/memory/runes_audit.md" YMIR_SEAT=wake-drain-check \
    SAGA_DRAIN_OWE=0 bash "$D" "$@" 2>&1
}
line() { printf '1700000000\t%s\tsignal\t%s\t%s\tclass=%s\n' "$1" "$2" "$3" "${4:-ask}"; }
long_text="QUESTION from a worker: $(printf 'the part past the cut %.0s' $(seq 1 40)) — the end of the question is here"
idof() { python3 -c 'import hashlib,sys; print("w"+hashlib.sha1(sys.argv[1].encode()).hexdigest()[:10])' "$1"; }
reset() { rm -f "$S"/.wake-* "$S/wake-ledger.log" "$H/hodd/memory/runes_audit.md"; }

# (a) a truncated wake survives ack --all-read
reset
line 1 short "a short report, shown whole" report > "$Q"
line 2 longone "$long_text" >> "$Q"
LONG_LINE="$(sed -n 2p "$Q")"; SHORT_LINE="$(sed -n 1p "$Q")"
out="$(drain drain)"
case "$out" in *"the end of the question is here"*) printf '     (the drain printed the long wake whole)\n' ;; esac
drain ack --all-read >/dev/null
if grep -qF -- "$LONG_LINE" "$Q" 2>/dev/null; then ok "(a) the truncated wake is still queued after ack --all-read"
else no "(a) the truncated wake is GONE after ack --all-read — queue: $(cat "$Q" 2>/dev/null | cut -c1-80)"; fi
grep -qF -- "$SHORT_LINE" "$Q" 2>/dev/null && no "(a) the wake shown whole was not acked" || ok "(a) the wake shown whole was acked"

# (b) an acked wake is re-printable by drain --id
SID="$(idof "$SHORT_LINE")"
out="$(drain drain --id "$SID")"; rc=$?
case "$out" in *"a short report, shown whole"*) [ "$rc" = 0 ] && ok "(b) drain --id $SID re-prints the acked wake whole" || no "(b) drain --id exit $rc" ;;
  *) no "(b) drain --id $SID could not re-print the acked wake — $(printf '%s' "$out" | head -2)" ;; esac
grep -qF -- "$SHORT_LINE" "$S/wake-ledger.log" 2>/dev/null && ok "(b) the ack wrote the wake's whole text to the ledger" \
  || no "(b) the ledger holds no whole copy of the acked wake"

# (c) a missing queue is reported, not read as empty
reset; rm -f "$Q"
out="$(drain drain)"
if printf '%s' "$out" | grep -q 'wake queue: MISSING'; then ok "(c) a missing queue file is reported"
else no "(c) a missing queue was read as: $(printf '%s' "$out" | grep -m1 'wake queue' || echo '<nothing>')"; fi
: > "$Q"; line 9 k9 "one" report >> "$Q"; drain drain >/dev/null; drain ack >/dev/null
[ -e "$Q" ] && ok "(c) acking the last wake leaves the queue file in place (empty, not absent)" || no "(c) the ack removed the queue file"

# plan test 2: an id never printed whole is refused by name
reset
line 1 short "a short one" report > "$Q"; line 2 longone "$long_text" >> "$Q"
LID="$(idof "$(sed -n 2p "$Q")")"
drain drain >/dev/null
out="$(drain ack "$LID")"; rc=$?
[ "$rc" != 0 ] && printf '%s' "$out" | grep -q "$LID" && grep -qF "the end of the question" "$Q" \
  && ok "(2) ack of a truncated id exits $rc, names it, and drops nothing" || no "(2) ack of a truncated id: rc=$rc — $out"

# plan test 4: --force drops it and writes one runes line naming the caller
out="$(drain ack "$LID" --force)"; rc=$?
n="$(grep -c 'wake.ack.force' "$H/hodd/memory/runes_audit.md" 2>/dev/null || true)"
[ "$rc" = 0 ] && ! grep -qF "the end of the question" "$Q" && [ "${n:-0}" = 1 ] \
  && grep -q 'wake-drain-check' "$H/hodd/memory/runes_audit.md" \
  && ok "(4) --force drops a never-printed id and writes one runes line with the caller" || no "(4) --force: rc=$rc runes=$n — $out"

# plan test 5: 50 wakes (some long, some collapsed reports) — ack --all-read drops only what was printed whole
reset; : > "$Q"
for i in $(seq 1 50); do
  case $((i % 5)) in
    0) line "$i" "k$i" "$long_text #$i" ;;
    1) printf '1700000000\t%s\tsignal\tk%s\teindri e%s reported: done #%s\tclass=report\n' "$i" "$i" "$i" "$i" ;;
    *) line "$i" "k$i" "wake number $i" ;;
  esac >> "$Q"
done
cp "$Q" "$T/all"
out="$(drain drain)"
drain ack --all-read >/dev/null
lost=0; while IFS= read -r l; do
  wid="$(idof "$l")"
  grep -qF -- "$l" "$Q" 2>/dev/null && continue
  # gone from the queue: it must have been printed whole (its id with the [id …] mark) and be in the ledger
  printf '%s' "$out" | grep -qF "[id $wid]" && grep -qF -- "$l" "$S/wake-ledger.log" || lost=$((lost + 1))
done < "$T/all"
hints=0; while IFS= read -r l; do wid="$(idof "$l")"; printf '%s' "$out" | grep -qF "$wid" && hints=$((hints + 1)); done < "$T/all"
[ "$lost" = 0 ] && ok "(5) 50 wakes: none dropped without being printed whole" || no "(5) $lost of 50 wakes dropped unseen"
[ "$hints" = 50 ] && ok "(5) every one of the 50 carries its own id" || no "(5) only $hints of 50 wakes carry their id"

# (d) start shows only the first SAGA_DRAIN_SHOW wakes: the ones it did not show survive a bare ack and ack --all-read
reset; : > "$Q"
for i in $(seq 1 31); do line "$i" "s$i" "start wake number $i" report >> "$Q"; done
drain start >/dev/null
after_start="$(awk 'END{print NR}' "$Q" 2>/dev/null || echo 0)"
drain ack >/dev/null
after_ack="$(awk 'END{print NR}' "$Q" 2>/dev/null || echo 0)"
drain ack --all-read >/dev/null
after_all="$(awk 'END{print NR}' "$Q" 2>/dev/null || echo 0)"
[ "$after_start" = 23 ] && ok "(d) start acks only the 8 it showed: 23 of 31 stay queued" \
  || no "(d) start left $after_start of 31 queued (want 23)"
[ "$after_ack" = 23 ] && [ "$after_all" = 23 ] \
  && ok "(d) a bare ack and ack --all-read after start drop none of the 23 it did not show" \
  || no "(d) after start, a bare ack left $after_ack and ack --all-read left $after_all of 23 unseen wakes"

[ "$fail" = 0 ] && echo "wake-drain-check: PASS" || echo "wake-drain-check: FAIL"
exit "$fail"
