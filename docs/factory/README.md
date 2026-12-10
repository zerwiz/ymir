# The factory's records

`specs/` holds the plan each Smíðja run committed before it built. `notes/` holds the write-up each run committed
after its review passed. Both are written by the run's own agents and arrive in the same pull request as the code.

How to send an errand to the factory: [smidja-factory-errands.md](../features/smidja-factory-errands.md).

## How the session store reads the trace

The session store (the scanner that reads every agent session on a seat) takes factory runs from one SQLite file:
`$YMIR_HOME/smidja/smidja.db`, or `$SMIDJA_DB` when set. It is in WAL mode, so a reader never blocks a run. Open it
read-only (`file:<path>?mode=ro`).

| Store table | Read from | Key | Fields |
|---|---|---|---|
| `session` | `sessions` | (seat, `smidja_id`) | `request`, `status`, `engineer`, `started_at`, `ended_at`, `total_tokens`, `total_cost`; tool = `smidja`; chain = `smidja_name` |
| `event` | `events` | (seat, `smidja_id`, `event_id`) | `type`, `name`, `payload_json`, `tokens`, `started_at`, `ended_at`, `phase_id` |
| `failure` | `events` of type `tool_call` with `payload_json.ok = false`; `gate_results` with `passed = 0`; `phases` with `status = 'fail'` | (seat, `smidja_id`, source row id) | the tool, gate or phase name; `violations_json` or `error` as the message |

- **Which model:** `agent_sessions` (`smidja_id`, `agent`, `model`, `context_tokens`, `context_window`).
- **Which errand:** the seat record `state/<errand>.meta` carries `road=factory` and `smidja_id=`. That joins a run to
  its errand, worktree and sender.
- **Only executed commands count.** A `tool_call` row is a command that ran. Quality commands are `tool_call` rows
  named `quality:<block>`, with `command` and `returncode` in the payload.
- **Reading new rows only:** keep the highest `rowid` seen per table and ask `where rowid > ?`. `sessions` and
  `phases` rows change after insert, so re-read those whose `ended_at` was empty last time.
- **Success** is `sessions.status = 'success'` together with every phase green and every gate's last answer passed.
  `bin/engine/ymir-engine.sh factory verdict <smidja_id>` answers exactly that.

The reader itself runs as a scheduled job on the seat; it is not part of this change.

## CHANGE LOG

- **2026-12-10** — written with the factory road (pull request #1028): what `specs/` and `notes/` hold, and how the
  session store reads the trace.
