---
name: arm-holder
description: The arm holder's auto mode — what the one session that holds the arm does with each kind of wake, and when it asks the operator.
doors: bin/voice/rodd-arm.sh, bin/agents/eindri-send.sh, bin/agents/decision.sh, bin/agents/pr-seal.sh, bin/notify/send.sh
---

# Mode: arm holder

Use it for the one session per machine that holds the arm, so every seat decides by the same rules.
The config `config/arm.yaml` is yours: the mode reads it, and never overwrites it.

## CHANGE LOG

- 2026-12-14 — errand plans-346-361: page written with its change.
