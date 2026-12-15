# Gather regenerates and re-reads a generated-register stop (P-0040, P-0023)

**Date:** 2026-12-15 · **Component:** forge · **Plan:** 443

## What broke

When a merge stopped because a hook left regenerated `INDEX`/capability files staged (or a conflict lay only
in generated registers), `bin/forge/gather.sh` reported a conflict with an empty file list and left the helm
nothing to resolve (P-0040). A generated-only conflict blocked the batch the same way.

## What changed

- `gather.sh` recognises the generated register set. On a merge stop with no conflicted file, or with only
  generated files conflicted, it runs `bin/gates/registers.sh generate` and `bin/records/weave-features.sh`
  in the batch worktree, re-reads the unmerged list, and names only the real files that remain.
- A generated-only conflict that regeneration resolves is staged/committed and the batch continues; when no
  file remains it says `clean after regeneration`. The catch-up merge path does the same.
- A merge stopped by a hook with an ordinary tree still reports `stopped` with the hook's own words and
  commits nothing past the hook.

## Test

`.agents/tests/gather.test.sh` — all passed, including the new case: two branches conflict on
`bin/README.md`, the stand-in generator writes the merged register, the batch completes, says
`clean after regeneration`, reports no `conflict[`, and the gates run once. Gate:
`bin/gates/checks.d/0517-gather-batch.sh`.

## Files

- `bin/forge/gather.sh`
- `.agents/tests/gather.test.sh`
- `bin/gates/checks.d/0517-gather-batch.sh`
- `docs/features/gather-a-batch.md`

## CHANGE LOG

- **2026-12-15** — written with the change (plan 443): gather regenerates and re-reads generated-register
  stops instead of reporting an empty conflict. Source: plan 443.
