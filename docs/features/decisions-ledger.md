# A decision is asked once

## What it is

A ledger of decisions. Each entry holds the question, the recommended answer with its reason, the default-on
date, whether it is reversible, and who is waiting on it. A second worker with the same question is pointed at
the entry instead of asking you again. Every new decision carries a default and a date: when it is marked
reversible and the date comes, the recommended answer applies by itself and the entry records "applied by
default". Money, secrets, a public repository and another person never default.

## What you need

- Your home. The entries are kept in its `state/` folder; each machine keeps its own ledger.

## The commands

```sh
bin/agents/decision.sh check "Which default port should the app use?"
bin/agents/decision.sh ask "Which default port should the app use?" \
  --recommend 4000 --why "nothing else listens there" --kind product --change-if "another app needs it" \
  --blocks build-hall --default-on 2026-12-22 --reversible
bin/agents/decision.sh list                      # what is open, with recommendations
bin/agents/decision.sh list --fleet              # every machine's open decisions
bin/agents/decision.sh head                      # at most five, ranked: blocks, security, money, then age
bin/agents/decision.sh answer D-0001 "use 4100" --word "my terminal, today"
bin/agents/decision.sh tell D-0001               # reach the workers that were not reached
bin/agents/decision.sh sweep                     # apply due reversible defaults; close built/retired plans
bin/agents/decision.sh digest --dry-run          # the daily Telegram digest, printed
bin/agents/decision.sh seed                      # which filed questions are the same one
```

A worker that asks with `bin/agents/reply.sh --ask` is checked against the ledger by itself. Its question ends
with `recommend: …` and `why: …`; the ledger checks it first, so an answered question is handed back at once and
an open one joins the same entry. A new question with a recommendation is recorded; without one it stays on the
question shelf as before.

The daily cron rows send one Telegram digest of the top five open decisions with a button each, and run the
daily sweep. A new decision does not message you on its own; the rest wait in the ledger.

## Two kinds of value

| Kind | Examples | What a worker may do |
|---|---|---|
| `product` | a name, a default, a layout, a price | go on with the recommendation; the merge or publish waits |
| `judgement` (default) | a threshold, a test, what counts as passing | never choose it; work around it |

## Defaults and the date

- `--default-on YYYY-MM-DD` sets the date; without it the date is seven days after the question is asked.
- `--reversible` marks a decision whose recommendation may apply on that date if you have not answered: a config
  line, a switch, a retirement of an unbuilt plan. It is refused when the decision touches money, a secret, a
  public repository or another person; those never default.
- `sweep` records `applied by default` on the entry and tells the errands it blocked. It also closes an entry
  whose plan is built, shipped, done or retired, with a pointer to the plan.
- `head` shows at most five entries, ranked by whether they block a worker, then security, money and age.

## Limits

- Two questions match when nearly all their words match and their numbers are the same. A reworded question may be
  asked twice.
- A question enters the ledger through `decision.sh ask`. Old filed questions are not moved in by themselves.
- The ledger is on one machine; `list --fleet`, `head` and `digest` read the others over ssh.
- A decision that is not marked reversible, or that touches money, a secret, a public repository or another
  person, waits for your word until its plan is closed.

## If it does not work

- `a new decision comes with --recommend and --why`: add both.
- `an agent never answers for the operator`: add `--word`, naming where the answer was given.
- `--reversible refused`: the decision touches money, a secret, a public repository or another person, so it is
  not allowed to default.
- A worker was told `the decisions ledger already holds it` but the question differs: ask again with `--new`.

## CHANGE LOG

- **2026-11-28** — opened with plan 388.
- **2026-12-03** — a worker's question is checked against the ledger first (plan 388): when a worker ends with
  `needs-decision`, its question goes through the ledger before anyone is woken; ask workers to end every
  question with `recommend:` and `why:` lines.
- **2026-12-15** — fix-plan-447 (plan 447): every decision carries a default and a date, reversible ones apply on
  the date and record "applied by default", the head shows at most five ranked, the daily digest is the one
  Telegram message with buttons, and the sweep closes decisions whose plan is built or retired. The prior
  appended 2026-12-03 section is folded into the body above. Source: plan 447, `hodd/reports/problems/root-cause-plans-2026-12-15.md`.
