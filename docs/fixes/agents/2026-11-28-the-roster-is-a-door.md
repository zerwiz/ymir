# The roster of figures is a door a window can read

**Component:** agents (plan 352 step 1)

## What was wrong

No door gave the figures as data. A window that wanted to send one out would have had to copy the list.

## What changed

`bin/agents/figures.sh --json` answers with every figure once: name, descriptor, roles, crafts, the card's own words,
and the model and harness the roster resolves from the home. It adds the registry's projects as id and name only. It
declares nothing itself; it joins `.agents/roles.yaml`, the cards, `agents-config.sh roster` and the home's registry.

## Proof

`bin/agents/tests/test_figures.sh`.

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
