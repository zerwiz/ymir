# A decision is asked once

## What it is

A ledger of decisions. Each entry holds the question, the recommended answer with its reason, and who is waiting on
it. A second worker with the same question is pointed at the entry instead of asking you again.

## What you need

- Your home. The entries are kept in its `state/` folder.

## The commands

```sh
bin/agents/decision.sh check "Which default port should the app use?"
bin/agents/decision.sh ask "Which default port should the app use?" \
  --recommend 4000 --why "nothing else listens there" --kind product --change-if "another app needs it" --blocks build-hall
bin/agents/decision.sh list                      # what is open, with recommendations
bin/agents/decision.sh answer D-0001 "use 4100" --word "my terminal, today"
bin/agents/decision.sh tell D-0001               # reach the workers that were not reached
bin/agents/decision.sh seed                      # which filed questions are the same one
```

A worker that asks with `bin/agents/reply.sh --ask` is checked against the ledger by itself.

## Two kinds of value

| Kind | Examples | What a worker may do |
|---|---|---|
| `product` | a name, a default, a layout, a price | go on with the recommendation; the merge or publish waits |
| `judgement` (default) | a threshold, a test, what counts as passing | never choose it; work around it |

## Limits

- Two questions match when nearly all their words match and their numbers are the same. A reworded question may be
  asked twice.
- A question enters the ledger through `decision.sh ask`. Old filed questions are not moved in by themselves.
- The ledger is on one machine. It is not shared across the fleet unless your home shares those files.
- There are no phone buttons for a decision yet.

## If it does not work

- `a new decision comes with --recommend and --why`: add both.
- `an agent never answers for the operator`: add `--word`, naming where the answer was given.
- A worker was told `the decisions ledger already holds it` but the question differs: ask again with `--new`.

## CHANGE LOG

- 2026-11-28 — opened with plan 388.

## 2026-12-03 — a worker's question is checked against the ledger first (plan 388)

When a worker ends with `needs-decision`, its question goes through the ledger before anyone is woken. If it is
already answered, the worker gets the answer at once. If it is open, the worker waits on that decision with the
others. If it is new and the worker wrote `recommend: …` and `why: …` lines, it is recorded. Ask workers to end every
question with those two lines.
