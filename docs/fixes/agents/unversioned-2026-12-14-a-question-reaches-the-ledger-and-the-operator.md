# A worker's question reaches the ledger, the fleet's one list and the operator

## What was wrong

- `reply.sh --ask` called the decisions ledger with no recommendation, which the ledger refuses, so no question ever
  entered it.
- Each machine kept its own ledger and no list read the others.
- `pending.sh` read neither the filed questions nor the problem register.
- Nothing sent an open decision to the operator with buttons.
- The question wake named `eindri-send.sh`, which never records the answer.

## What was built

- `reply.sh --ask` takes `--recommend`, `--why`, `--kind`, `--change-if`; the briefs tell workers to give them.
- `decision.sh list --fleet` and `head` read every working machine's ledger over ssh; `answer --on <machine>` answers it there.
- A new decision in the real ledger is sent once through `bin/notify/send.sh --ask` with three buttons.
- `pending.sh` lists open questions, every machine's decisions and one line per problem register.
- The wake names `eindri-answer.sh`.

## Proof

- `bash bin/agents/tests/test_decision.sh` → 40 ok. `bash bin/agents/tests/test_reply.sh` → 59 ok.
- `decision.sh list --fleet` on a seat with three decisions of its own listed nine, from three machines.

## CHANGE LOG

- 2026-12-14 — wire-the-unwired: written (audit rows P-0051, P-0052, P-0053, P-0055, P-0056).
