# Every seat grades its own well

**Date:** 2026-12-11 · **Component:** records (council ruling of 2026-12-11, item 3)

## What was wrong

The only scheduled grading was inside the heart's nightly housekeeping. The engram is per machine, so another seat's
well was never graded and read `healthy false · grading has never run`.

## The fix

- The shipped schedule has a `@forge,dev` row: `bin/records/mimir.sh grade --apply --no-documents`.
- `--no-documents` grades the engram and moves no document. The documents are shared by the fleet, so only the heart
  moves them. An existing home needs the row copied into its own `config/cron.yaml`.

## Proof

```
bin/records/mimir.sh grade --apply --no-documents
bin/records/mimir.sh memory
```

## CHANGE LOG

- **2026-12-11** — written by errand `council-fix-well-vault`.
