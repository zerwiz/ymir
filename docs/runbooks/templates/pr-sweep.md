# Land every open pull request

A template. Copy it into your own home and fill in each `<…>`.

## When to use

Many pull requests wait and must reach main safely.

## Before you start

- You hold the arm: `bin/voice/rodd-arm.sh who`.
- The judge is a different model from the writer.

## Steps

1. List the open pull requests and their checks.
2. Gather small finished errands into one batch: `bin/forge/gather.sh`.
3. Have each head judged, then merge only an approved, green one: `bin/forge/judge-merge.sh`.
4. Send rework back to one worker with every item in one brief.

## Check it worked

- Main is green.
- Each merged pull request has its fix note.

## If it fails

- A red check is mended at most three times, then asked about.
- Never merge past a red, held or draft pull request.

## CHANGE LOG

- 2026-12-14 — written for plan 362 (errand plans-362-377).
