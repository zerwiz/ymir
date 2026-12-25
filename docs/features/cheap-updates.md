# Cheap updates: one candidate, one judge, the small steps local

**What it is.** The way a change lands on few tokens (plan 429, RULES/59). Branches are merged into one candidate and
proven on every machine first; one judge reads the candidate; the small reading steps run on the fleet's own models.

**Why it exists.** On 2026-12-14 the fleet judged 72 open PRs one by one, each sometimes three times, and woke a
watcher for every report. Most of that work was ordinary reading.

## What you can run

```bash
bin/apps/apps.sh update smidja --ref <candidate-branch>   # install an app's candidate; it stays until merged
bin/apps/apps.sh check smidja                             # its own check
bin/forge/candidate-table.py --head <sha> --expect heart,heimdall --apps smidja,rodd rows/*.json
printf '%s' "$report" | bin/model/cheap-step.py summarise # a small step on the local model (exit 4: use the cloud)
bin/ward/cheap-measures.py --days 1                       # wakes an hour, judge runs, local share
```

## The rules it keeps

- **One judge at a time.** `YMIR_JUDGE_CAP` (default 1) bounds the fleet; 0 leaves only the governor's room.
- **A candidate table or no PR.** `candidate-table.py` exits 1 while any machine has no row, is unreachable, answered
  for another head, or shows a red or blank cell, so a judge can refuse a PR with no table.
- **Local steps stay local and safe.** The text is scanned for secrets first and never sent if one is found; the
  endpoint must be loopback or the tailnet; the answer only proposes (a local model never approves a T2 or security
  change); the ledger keeps counts, not text.

## What is not here

The judge's model is the operator's own row, and RULES and gates still go to the Allfather's seal. Cloud spend by model
lives in the session store, so `cheap-measures.py` says so instead of guessing.

## CHANGE LOG

- 2026-12-25 — added with plan 429.
