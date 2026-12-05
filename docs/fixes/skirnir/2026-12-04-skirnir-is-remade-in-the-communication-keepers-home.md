# Skírnir is remade in the communication keeper's home

**Date:** 2026-12-04 · **Component:** skirnir · **Found by:** the operator: "Skírnir is a broken application atm. it's too nerfed"

## What broke

Plan 101 made the live assistant a mouth with no hands: every action request was refused, a draft was "not covered by
anything approved", and the card's `bin/skirnir/*` allowance named a path that does not exist. The 2026-11-28 build gave
the outbound guard but wired it nowhere, and left the remake itself unbuilt.

## The fix

- **The remake is switched by the home.** `systems/skirnir/services/keeper.py` runs only when
  `$YMIR_HOME/keepers/communication/autonomy.yaml` exists. Without it, plan 101's walls are exactly as before.
  `keeper-init.sh` makes the home from the template in `systems/skirnir/keeper/` (charter, autonomy, rules, skills,
  drafts, and a never-say list copied from the example); `keeper-init.sh --off` removes only the switch.
- **Allow by default, refuse precisely.** For the owner, a request is read (answered as the ordinary question it is),
  drafted (filed in `drafts/`, nothing sent), sent (to the operator, through the guard; to anyone else held as a
  decision) or irreversible (held as a decision with buttons). Nothing ordinary is refused. A level the file sets that
  is unknown, or freer than the class allows, reads as the safe default.
- **The outbound guard is wired.** `telegram.py` passes every reply through it when the keeper is on: redacted with the
  entry named, or held with the entry cited. A guard that fails, or a missing never-say list, holds the message.
- **Alerts as one message with buttons** (`keeper.py alert --kind ...`): meeting cancelled or moved, a letter that
  needs him, a promotion.
- The card's allowance now names `systems/skirnir/services/*`, except `keeper-init.sh`, which stays at ask: it is the
  switch for plan 101's reversal, and plan 390 leaves that to the operator (a later, more specific rule wins).

## The test

`systems/skirnir/tests/test_keeper.py` (9) with the recorded turns in `keeper_turns.json`: a cancelled meeting, a
promotion, a real request, a draft, a move, a payment, a send to a partner, and one that touches each of the secret and
NDA entries; the engine, run for real with and without the home, refuses nothing ordinary with it and keeps the walls
without it. The outbound guard's own 7 still pass.

## Not done

The arm still relays its mail and calendar alerts as raw lines: the composer is built, the arm's side is not moved.
The assistant's URL wall (no link in any answer) is shared with every other tier and is unchanged.

## CHANGE LOG

- 2026-12-04 — written with the fix.
