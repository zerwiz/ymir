# The fix step reads the judge's TOON items, one per line, and names the shelf it read

**Date:** 2026-12-04 · **Component:** forge

## What was wrong

1. `bin/forge/rework-spawn.sh` read the judge's items from a `## Findings` heading. The current judge reports carry no
   such heading: their items live in the TOON tail `verdict[1]{result,count,list,seal}`. The fallback then handed the
   worker the raw lines after the word NEEDS-REWORK, so the whole TOON row reached the brief as one welded line.
2. The shelf comes from `BROKK_STATE_OVERRIDE` first. A by-hand run from a seat reads that seat's own shelf, finds no
   verdict and says only "nothing to rework", which hides that it looked in the wrong place.

## The change

- `judge-merge.sh` hands its own extraction to the fix step as `YMIR_REWORK_ITEMS`, one item per line (the same split
  as its PR comment).
- By hand, `rework-spawn.sh` reads the report's TOON tail (the parse `judge-merge.sh` uses) and splits the list cell
  at its numbers. `## Findings` and the lines after the verdict word remain the fallbacks.
- The "no verdict" line names the shelf it read; the "not NEEDS-REWORK" line names the report.
- `--help` prints the header only, through the `# Exit:` line, found by pattern rather than a fixed line number (it printed code lines before, then stopped mid-header once the header grew); the test asserts the exit line is printed.

## Proof

`bin/forge/tests/test_rework_spawn.sh` gains a TOON-only report, handed items and the named shelf: 22/0. Against the
previous `rework-spawn.sh` it fails 5 of 22. `bin/forge/tests/test_judge_merge.sh`: 79/0.
