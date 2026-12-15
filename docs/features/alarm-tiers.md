# Alarm tiers and the morning digest

Only real trouble wakes the agent at the helm. Everything else waits for one report a day.

## The three tiers

| Tier | What happens |
|---|---|
| page | The helm is woken. The phone follows the severity, as before. |
| digest | Nobody is woken. The line goes into the day's ledger. |
| off | Nobody is woken and nothing is shown. The digest counts it. |

A question for the operator still reaches the phone in every tier.

## Change what wakes

Edit `config/alarm-tiers.yaml` in your home. The first rule that matches wins. A machine can have its own rules
under `machines:`. With no home table, `config/alarm-tiers.yaml.example` is used.

## The wake batch

Wakes that do page are raised in one batch every 20 minutes, not one by one. The operator's voice, a worker's blocking
question and a CRITICAL page still wake at once. Change the window with `BROKK_WATCH_WAKE_BATCH_SECONDS` in
`config/watch.env` in your home (0 = at once). See `config/watch.env.example`.

## The digest

From 07:30 each machine writes `state/alarms/digest-<date>.md` and sends one wake. It holds the alarms by kind, CPU
and RAM by unit, disk growth, governor pauses, quiet errands, merges and refused pushes, open decisions and token
spend.

- Read it now: `bin/notify/digest.sh print`
- Count the alarms: `bin/notify/digest.sh count --since 12`

## CHANGE LOG

- **2026-12-15** — sindri (errand plan 430): written with the alarm tiers and the morning digest. Source: plan 430.
- **2026-12-15** — Sindri: added *The wake batch*. Why: the operator asked for the wake queue every 20 minutes on all machines.
