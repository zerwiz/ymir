# The rework note said per head, and showed a row the script no longer prints

**Date:** 2026-12-05 · **Component:** forge

## What was wrong

A judge read [`2026-12-04-review-fix-merge-without-a-person.md`](2026-12-04-review-fix-merge-without-a-person.md)
against the code and found the record disagreeing with it in two places:

- item 2 of *The change*, and the last line of *What it does not do*, said the fix step is bounded at "three
  attempts **per head**". `bin/forge/rework-spawn.sh:115-122` counts **per pull request, across heads**, and
  `bin/forge/tests/test_rework_spawn.sh` asserts that. A worker's push makes a new head, so a count per head would
  never stop — the note described the fault the code had already been mended to avoid.
- its `## Proof` block showed a **six-column** `--dry-run` row. This head prints seven, the sixth being `reply_to`,
  and the spawn road refuses to seat anything without that return address.

## The change

No code changed: the script and its test were already right, and this rework touched only the record.

- One dated `## Correction` appended to the note above, saying the bound is per pull request across heads and that
  the row carries the return address (RULES/06 — a record is appended to, never rewritten).
- This note, so the delivery gate has the added record it demands of any push (`fixes-guard` accepts a note that is
  **added**; an appended correction is not a new file, and `branch-guard`'s document road likewise allows fix notes
  added only).

## Proof

`bin/forge/tests/test_rework_spawn.sh` — 27 passed, 0 failed. Gate row `9220-rework-spawn` PASS. The row quoted in the
correction was measured at this head with the state and data shelves pointed at a scratch folder and the same pull
request read through `gh`, so it is the script's own output:

    rework-spawn[1]{pr,head,attempts,report,brief,reply_to,would_seat}
      "998","8c857a5c70c1","1/3","…/eindri-reports/pr-zerwiz--ymir-998-review.md","…/data/rework-998-8c857a5/brief.md",
        "arm:<machine>","einherjar-spawn.sh rework-998-8c857a5 … --mode local-only --harness pi --effort high --reply-to arm:<machine>"
