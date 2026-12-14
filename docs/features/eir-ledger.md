# Eir's ledger — what broke, and what broke again

Every Eir run writes one line per surface into your home, so a fault that is mended every night is no longer silent.

## Where it is

`state/eir/ledger.jsonl` in your home. Each line says when, which machine, which surface, the verdict (green, red,
mended, mend-failed or skipped), the cause, and the fix. It only grows.

## The repeat rule

A surface that breaks on two different days within seven, on one machine, is named to the arm holder once a week, so
somebody looks for the cause.

```mermaid
flowchart LR
  E[Eir checks every surface] --> L[(the ledger)]
  L --> R{broke on 2 days in 7?}
  R -->|yes| A[the arm holder is told, once a week]
  R -->|no| Q[nothing to say]
```

## CHANGE LOG

- 2026-12-14 — plan 356 Part 3: written with the ledger.
