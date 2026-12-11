# 2026-12-11 — the heart is the one data store; a seat keeps only a backup

## Why

Every seat wrote its own clone of the home, and each drifted. Measured on one morning: seats more than a hundred
commits behind, hundreds of uncommitted files, commits that were never pushed, plan numbers taken twice, and merge
fights on the live logs (plan 126).

## What changed

- **A home door on the heart** (`ymir/homedoor/`, run by `bin/vault/home_door.py`, unit `home-door.service`). It
  reads a file; writes named files with the hash each was read from, and refuses a stale one; appends to a log
  without a merge; and takes the next plan number. It listens on loopback, behind the door token ward (plan 194).
  The heart commits each write; `home-sync.sh push` carries it off-site.
- **A seat writes through it.** `home-sync.sh begin`, `ship` and `status` keep their names. `plan.sh new` asks the
  heart for the number. The seat's clone is a backup, refreshed by `home-sync-clock.sh` every 5 minutes and at
  session start. A file changed on the seat and not yet shipped is never overwritten.
- **Heart down:** writes wait in the seat's journal and are sent in order. No plan number is given meanwhile.
- **The canary** has a new link, `home`: a write from this seat lands on the heart, nothing waits in the journal or
  was refused, and the backup is fresh. A failure is a "Needs you" row.
- **Migration:** `home_door.py migrate` sends a seat's unshared files once, by name, and holds backups, per-seat
  config, secret-like content and retired paths.

## The switch

Nothing changes until the fleet registry (`hodd/data/fleet.json`) carries `"home_door": true`.

## Proof

`tests/core/test_homedoor.py`: a stale write is refused; two seats appending at once never conflict; the journal
flushes in order after an outage; ten plan claims from two seats at once get ten different numbers.
`systems/canary/test/cycle_test.exs`: a waiting journal is a "Needs you" row.

## CHANGE LOG

- **2026-12-11** — an Eindri (errand heart-home-door): written with the change.
