#!/usr/bin/env bash
# wake-drain — the drain presents before it consumes (plan 425's guard).
#
# A truncated wake survives ack --all-read, an acked wake is re-printable from the ledger by drain --id, a missing
# queue is reported (never read as 0 pending), and a forced ack writes one Runes line. Runs in a throwaway state dir.
gate wake-drain "an ack drops only what was printed whole, and the ledger keeps it (plan 425)" \
     bash "$ROOT/bin/gates/checks/wake-drain-check.sh"
