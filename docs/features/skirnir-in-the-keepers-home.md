# Skírnir in the communication keeper's home

**What it is.** The assistant you talk to on Telegram used to refuse every action. In the keeper's home it reads,
drafts and files freely, sends only through a guard, and hands you anything it cannot undo as a decision with buttons.

## Turn it on, turn it off

```bash
systems/skirnir/services/keeper-init.sh        # makes the home from the template; never overwrites a file
systems/skirnir/services/keeper-init.sh --off  # removes only the switch; the old walls stand again
```

The switch is the file `autonomy.yaml` in `keepers/communication/` of your home. Make `rules/never-say.yaml` yours: the
template is only an example, and no agent edits it.

## What you will see

- "Summarise my day", "what is in my inbox": answered, not refused.
- "Draft a reply to the supplier": filed in `drafts/`, with a line saying nothing was sent.
- "Move my meeting to Friday", "pay the invoice", "send the report to the partner": held, with buttons to go ahead,
  change it or drop it. Nothing happens until you answer.
- A reply that holds a secret or an address is redacted, naming the entry; one that touches a hold entry is held.
- Alerts (a cancelled meeting, a letter that needs you) can come as one message with buttons.

## What each refusal means

"Held for you": the keeper would have spoken for you, reached someone else, or done what cannot be undone.
"I held a message back": the outbound guard fired; the entry is named, and every hit is logged by entry id.

## Not yet

The arm's own mail and calendar alerts still arrive as raw lines. Links are still dropped from answers.

## CHANGE LOG

- 2026-12-04 — written with the keeper's remake (plan 390).
