# Talk between machines and agents

A template. Copy it into your own home and fill in each `<…>`.

## When to use

An agent on one machine must reach an agent on another.

## Before you start

- The fleet registry names both machines and their roles.
- You know who holds the arm there: `bin/fleet/arm-send.sh --who`.

## Steps

1. Send one plain line with `bin/fleet/fleet-tell.sh`.
2. Say who you are and what you want back.
3. Wait for the answer. A line handed over is not yet done.

## Check it worked

- The other side answered, or its wake queue shows the line.

## If it fails

- The machine is unreachable: say so, and do not retry in a loop.
- Never type into another pane by hand.

## CHANGE LOG

- 2026-12-14 — written for plan 362 (errand plans-362-377).
