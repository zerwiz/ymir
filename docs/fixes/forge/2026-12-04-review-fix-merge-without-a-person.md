# Review, fix, merge — without a person in the middle

**Date:** 2026-12-04 · **Component:** forge

## What was wrong

The house could review and it could merge, and between those two doors sat a hole. A judge's **NEEDS-REWORK** was
delivered by `wake_author`: one line to the arm holder's wire and one typed into a pane. If no agent was awake on the
right machine — or the only agent able was busy backing up another — the pull request waited for a person.

The Allfather's words, 2026-12-04: *"we need to be able to fix this without the cloud room worker. it's only back up…
REVIEW; FIX; AND FUCKIGN MERGE!"*

## The change

`bin/forge/rework-spawn.sh` — the FIX step, local:

1. reads the verdict for that **head** from the report shelf and refuses if it is not NEEDS-REWORK;
2. bounded: at most three attempts per head, then it stops and says a person should read it (a loop that cannot
   converge is a fault, not a wheel);
3. writes one brief naming the branch, the judged head, and every item **verbatim**;
4. seats a worker through the one spawn road, `--mode local-only`, so it pushes to the branch that already has the
   pull request rather than opening a second one;
5. records the attempt, so the next review-watch pass judges the new head and `judge-merge` merges it.

`judge-merge` calls it at the point where it used to only wake a seat, best effort (`YMIR_AUTO_REWORK=off` disables it).
A failed fix never hides the verdict, and the window is unchanged: no merge on red, pending or conflicted.

## Proof

    bin/forge/rework-spawn.sh 996 --repo zerwiz/ymir --dry-run
    "996","589213c98aab","1/3","…/pr-zerwiz--ymir-996-review.md","…/hodd/data/rework-996/brief.md",
      "einherjar-spawn.sh rework-996 … --mode local-only --harness pi --effort high"

The brief carries the judge's first item verbatim (`bin/forge/gather.sh:70` truncates its own help…).

## What it does not do

It does not fix a red gate, and it does not answer a question that needs the operator. It does not touch a claim or a
lease. And it stops at three attempts by design.

## Correction (2026-12-05, the third rework of #998): the bound is per pull request, and the row carries the return address

Two statements above are stale, and the code is the truth for both.

**The bound.** Item 2 of *The change* and the last line of *What it does not do* say "three attempts per head". The
count is kept **per pull request, across every head**: `bin/forge/rework-spawn.sh:115-122` writes one line per seated
worker to `<state>/.rework/pr-<number>[.<owner>-<repo>]` and compares that count with `MAX` before anything is
spawned, because a worker's push makes a new head and a count per head would never stop. The same block holds the
second half: a repeat call on a head that already has a worker waits for its push instead of seating a second one.
The mutation is pinned — counting per head instead of per pull request fails three rows of
`bin/forge/tests/test_rework_spawn.sh`.

**The row.** The `## Proof` block above shows a six-column dry run; this head prints **seven**, and the sixth carries
the return address the spawn road demands (`--reply-to arm:<machine>`, or `YMIR_REWORK_REPLY_TO=issue:<owner>/<repo>#<pr>`):

    rework-spawn[1]{pr,head,attempts,report,brief,reply_to,would_seat}
      "998","8c857a5c70c1","1/3","…/eindri-reports/pr-zerwiz--ymir-998-review.md","…/data/rework-998-8c857a5/brief.md",
        "arm:<machine>","einherjar-spawn.sh rework-998-8c857a5 … --mode local-only --harness pi --effort high --reply-to arm:<machine>"

Measured at this head on 2026-12-05 with the state and data shelves pointed at a scratch folder and the same pull
request read from `gh`, so the row is the script's own output and the home was not touched. Without that column the
proof above would print a row the script no longer writes.

`bin/forge/tests/test_rework_spawn.sh` 27 passed, 0 failed; gate row `9220-rework-spawn` PASS.
