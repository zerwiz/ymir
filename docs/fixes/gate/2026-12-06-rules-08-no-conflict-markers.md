# RULES/08 carried conflict markers on the branch

**Date:** 2026-12-06 · **Component:** gate

## What was wrong

Merging `main` into the author's-road branch left conflict markers in `RULES/08-delivery-gate.md`, and that state was
committed and pushed to the branch. It never reached `main`.

## The change

The conflict is resolved: main's change-log entry is kept, and the superseded lines name the author's road in place with
the old wording in the CHANGE LOG.

## Proof

`grep -nE '^(<<<<<<<|=======|>>>>>>>)' RULES/08-delivery-gate.md` prints nothing.
