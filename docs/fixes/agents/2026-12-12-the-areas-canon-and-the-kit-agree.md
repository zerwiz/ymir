# The areas canon and the kit copy agree again

**Date:** 2026-12-12 · **Component:** agents (areas)

## What was wrong

`areas-guard.sh` failed on `main`: the canon (`.agents/areas.yaml`) said the docs area owns "the baton" where the kit's
plain copy (`bin/collab/kit/areas/canon.yaml`, plain by default since kit 2.0.0) says "the handoff".

## The fix

The canon says "the handoff", the plain word the kit already travels with.

## Proof

```
bash bin/gates/guards/areas-guard.sh   # every canon area is answered; exit 0
```

## CHANGE LOG

- **2026-12-12** — forseti (the heart's PR loop), at the operator's word: "Fix all issues."
