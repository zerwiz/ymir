# hlidskjalf · 2026-12-09 — the feature page's change log names no machine

**Component:** hlidskjalf · **Branch:** `yggdrasil/glitnir-every-project` (PR #1018) · **File:**
`docs/features/hlidskjalf-the-control-plane.md`

## Why

The two CHANGE LOG lines this PR added to the Hlidskjalf feature page named the seat that wrote them together with
its machine, in parentheses. This repository is public and names no real host (RULES/04, RULES/25). The heart's PR
loop found it in its audit of the PR before the judge read it.

## What changed

Both lines now name the seat only (`Hœnir, plan 401`). Nothing else in the page or the PR changed.

## Proof

`git diff origin/main...HEAD | grep '^+'` on the PR shows no machine name in any added line.
