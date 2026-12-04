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
