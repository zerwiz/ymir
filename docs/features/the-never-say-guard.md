# The never-say guard

**What it is.** A check for one message before it leaves. Everything is allowed unless it is on your list, or is a
secret or an address. A match is withheld or held, and the answer always names the rule that caught it.

**It is not wired in yet.** Nothing sends through it. The assistant still runs behind its own walls.

## What you need

Your list, at `$YMIR_HOME/keepers/communication/rules/never-say.yaml`. Start from
`systems/skirnir/never-say.example.yaml`. Only you edit it.

## The commands

```bash
python3 systems/skirnir/services/outbound_guard.py check --text "Lunch moved to noon."
printf '%s' "the message" | python3 systems/skirnir/services/outbound_guard.py check
```

## What you will see

| Verdict | Exit | Meaning |
|---|---|---|
| `pass` | 0 | nothing matched and every entry was checked |
| `pass` with `unjudged` | 3 | nothing matched, but the listed entries need judgement and nothing judged them |
| `redact` | 10 | the match reads `[withheld: <entry>]`; the rest may leave |
| `hold` | 11 | nothing leaves; you decide |

## Limits

- Entries with no words or patterns are not judged. No classifier exists yet.
- A password made of ordinary letters only is not recognised.
- A dotted number that looks like an IP address is withheld, even when it is a section number.
- Machine names come from the fleet registry. A name that is also an ordinary word is withheld.
- Hits are logged with the rule's name only, in `$YMIR_HOME/state/skirnir-guard.jsonl`.

## If it does not work

`no-list` means your list is missing or half-written. Fix the file; until then every message is held.

## CHANGE LOG

- 2026-11-28 — written.
