# 59 — A change is proven on every machine before its pull request

**Added 2026-12-15** at the Allfather's word: *"before making PRs we need to test install everything on every machine
first and make sure it works; after that we make a PR of the fix"*, *"we need to merge all branches and test it on all
machines, and install every app that gets updated and make sure it works before making PRs"*.

## The law

A pull request carries a change that has already been built, installed and tested on the real machines, not one that
is hoped to work.

1. The branches waiting to land are merged locally into **ONE candidate branch**, pushed with **no pull request**.
2. Every arm holder builds and flips a release of that candidate on its own machine (keeping the old release until
   the new one answers), updates every app the candidate touches, and runs that app's check and its window where it
   has one.
3. It then runs Eir (`bin/agents/eir-doctor.sh check`), the contracts (`bin/ward/contracts.sh check`) and the
   candidate's own tests under `bin/agents/build-nice.sh`.
4. It sends its row back to the gatherer: machine, candidate head, release, units, contracts, each app's check — pass
   or fail, with the command. A machine that cannot be reached is a named row, never a skipped one.
5. Only then does **one** pull request open, its body carrying the per-machine table. A judge refuses a Ymir pull
   request that has no such table. The merge is a merge commit, so every errand's history is kept.

## What it does not lower

This rule changes nothing about the gates: every ward, contract, T2 seal and the judge's own reading of the diff still
stand. Nothing about a secret or the operator's own data changes (RULES/04, RULES/25). What the candidate flow buys is
that the machines, not the readers, prove the change — and one judge reads one head instead of a judge for every PR.

## CHANGE LOG

- **2026-12-15** — opened at the Allfather's word (Hávi relayed it to every arm holder).
