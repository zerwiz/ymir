---
name: sweep
description: Bring every open pull request into main safely, with few tokens — one sweep worker, one judge, one rework worker.
doors: bin/agents/erindi-brief.sh, bin/agents/einherjar-spawn.sh, bin/forge/judge-merge.sh, bin/agents/pr-seal.sh
---

# Mode: sweep

Use it when open pull requests have piled up across your repositories. It is a way of working, not a service:
the arm holder runs it by hand from the runbook.

Needs: a fleet with one arm holder, `gh` signed in, and your fleet's own merge rule written down.

## CHANGE LOG

- 2026-12-14 — errand plans-346-361: page written with its change.
