# A decision is asked once: the ledger on Urðr's store

Date: 2026-11-28 · Component: agents (decisions) · Plan 388

## What was wrong

Workers filed the same question again and again, often without a recommendation. The session head showed a count of
questions, not what to decide.

## What changed

- `bin/agents/decision.sh`: `check`, `ask`, `answer`, `tell`, `list`, `show`, `head`, `seed`. One decision is one
  append-only file of events: open as `state/<id>.decision` (the files the head and the wake drain already counted),
  moved once to `state/decisions/` when answered, never deleted.
- A new decision needs a recommendation and a reason. A product value may be gone on with and needs a change-if line;
  a judgement value is never chosen by an agent.
- `answer` is refused without `--word` (where the operator said it), and tells every errand it blocked. An errand
  that could not be reached stays owed; `tell` tries again.
- `reply.sh --ask` reads the ledger first: a recorded question is answered or pointed at its id, and nothing is
  filed. `--new` asks it all the same. An unreadable ledger changes nothing.
- The session head lists open decisions with their recommendations; `pending.sh` (MCP `ymir_pending`) lists them too.

Proof: `bash bin/agents/tests/test_decision.sh`, `bash bin/agents/tests/test_reply.sh`,
`bash bin/time/tests/test_saga_head.sh`.

## CHANGE LOG

- 2026-11-28 — opened with plan 388.
