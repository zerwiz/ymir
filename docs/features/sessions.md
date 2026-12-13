# Sessions — every agent session on this machine, from every tool

`ymir sessions` reads the sessions your agent tools wrote — Claude Code, pi, Codex, Hermes and opencode — into one
local index. It turns them into each project's sessions, recurring failures, cost and **the next updates**. It works
completely on **one computer**: no heart, no second machine, no model needed.

## What you need

- Nothing beyond the tools you already use. The first scan reads the last 30 days (`--since DAYS` changes that).
- Optional: a judge model, see below. Without one everything else still works.

## The commands

| Command | What it does |
|---|---|
| `ymir sessions scan` | Reads only the new bytes of each session (byte offsets for files, time/id for the databases). |
| `ymir sessions list [--project P] [--tool T]` | Sessions, newest first, with project, spans, errors. |
| `ymir sessions decisions` | The same failure across tools, once, with every session it hit. |
| `ymir sessions updates [--project P]` | The next updates, each with its source session and a one-line action. |
| `ymir sessions alerts` | Task-failure rate, cost per session and judged quality, per project and per tool (7 days against the 7 before). |
| `ymir sessions judge` | The judge pass (below). |
| `ymir sessions brief` | The "what to update" lines for a morning brief. |
| `ymir sessions export --otlp URL` | Optional OTLP/HTTP export. Off unless you name a collector. |

Add `--fleet` to `list` to also fetch other seats' summaries. This machine asks and names the seat of every row; the
default never asks. Panels: **Sessions** (all tools), **Decisions** (failures across tools) and the **Projects** panel's
sessions column all read this machine's index.

## The fleet scanner — what fails, on every machine

The commands above answer *what happened here*. The scanner answers *what keeps failing, everywhere*. Every machine
reads its own Claude Code, Codex and pi logs, keeps one line per **executed** tool call, and sends it to the heart's
Postgres. A call with no result never ran and is not counted; `cat guards.sh` is not a run of `guards.sh`.

You need Node 22.18 or newer on each machine. The reader is
[session-scan](https://github.com/mpazik/session-scan), shipped inside Ymir; nothing is downloaded.

| Command | Where | What it does |
|---|---|---|
| `ymir sessions collect` | any machine | Reads only files that grew since last time; appends to `state/sessions/outbox/<machine>.ndjson`. First read: the last 30 days (`--all` for everything). |
| `ymir sessions report` | any machine | Failure rate by machine, harness, project, tool, script, model and day, and the error kinds. `--from <folder>` merges several machines' files; `--public` hides names. |
| `ymir sessions ship` | any machine | Sends new lines to the heart. With no heart it says so and keeps them. |
| `ymir sessions sync` | every machine, hourly | `collect` then `ship`. |
| `ymir sessions score` | where julia is reachable, with the database | julia gives each failure a cause class and a risk. |
| `ymir sessions nightly` | the heart, daily | `score`, then the digest: the three largest causes become one skuld ticket each and a lesson in the well. A cause that already has its ticket gets that night's counts as one comment a day. When julia does not answer, the tickets are filed unscored, by error kind, and the job still succeeds. `--dry-run` writes neither. |
| `ymir sessions serve` | the heart | The read-only JSON API below. |

### Set it up on a fleet

1. The heart needs a Postgres database. With none of your own, raise the small one Ymir ships, on the heart,
   from its installed runtime (loopback only, 256 MB). Name the password once and keep the address in the vault:

   ```bash
   pw=$(openssl rand -hex 24)
   printf 'postgresql://ymir_sessions:%s@127.0.0.1:22091/ymir_sessions' "$pw" | bash ~/ymir-runtime/bin/vault/hodd-set.sh --stdin YMIR_SESSIONS_PG_URL
   YMIR_SESSIONS_PG_PASSWORD="$pw" docker compose -f ~/ymir-runtime/deploy/compose/sessions-db.yaml up -d
   ymir sessions migrate
   ```

   `migrate` creates the `agent_sessions` tables and is safe to repeat.
2. Every other machine needs only its row in the fleet registry and ssh to the heart: `ship` sends the lines to the
   heart's pinned runtime. The database never leaves loopback and no other machine holds its password.
3. For scoring, the default is this machine's own rail. A heart with no `julia-1` of its own names another
   machine's in its `secrets/platform.env`: `JEV_LOCAL_URL=http://<rail>/v1/systemone`. The key is
   `JEV_LOCAL_API_KEY`, or the rail's `LLAMA_SWAP_API_KEY` when that is unset.
4. Add the two schedule rows from `config/cron.yaml.example` to your own `config/cron.yaml`.

### How much to trust julia

julia is small and fast. Measured on nine clear-cut errors it named the cause 7 times, and it reads
"No such file" as `environment`. Its risk number did not follow real harm at all, so nothing acts on it.
The `error_kind` column is plain pattern matching and is the firmer of the two.

### The API

Loopback only, no login, GET only. Put your own gate in front of it. Port `27431` (`--port`, or
`YMIR_SESSIONS_API_PORT`) — a random five-digit number in `10000–32767`, checked free with `ss -ltnH`,
as RULES/07 C requires.

| Path | Answers |
|---|---|
| `/sessions/summary?days=30` | `{days, calls, failed, rate, sessions, seats[], error_kinds[]}` |
| `/sessions/failures?by=seat\|project\|tool\|model\|day&days=30` | `{by, days, rows: [{<by>, calls, failed, rate}]}` |
| `/sessions/classes?days=30` | `{days, classes: [{cause_class, failures, risk, seats, ticket_id}]}` |
| `/sessions/<session id>/timeline?seat=<seat>` | `{sid, events: [{seat, event_id, ts, harness, project, tool, scripts, model, is_error, exit_code, error_kind, excerpt, cause_class, risk}]}` |
| `/sessions/lessons` | `{lessons: [{cause_class, day, content}]}` |

### What leaves the machine

Machine, session id, time, harness, project folder name, worktree name, tool, script file names, model, whether it
failed, and for a failure the last 240 characters of its output with secrets, e-mail addresses and your home path
masked. Never prompts, replies, full commands or successful output. A session inside the vault is not read out at all.

## What is stored, and what is not

Spans follow the OpenTelemetry GenAI conventions, pinned to version 1.37.0 (they are still marked Development), with
`ymir.*` attributes for project, seat, tool and branch. Tokens, counts, a one-line error and the last prompt are kept.
**The raw transcript is never copied**; it stays where the tool wrote it.

Before anything is written, the house secret patterns, bearer tokens, e-mail addresses and the vault mount are masked.
A session whose working folder is inside the vault is counted only: no path, title, prompt, project or spans.
`--public-view` (and the panel's shared view) drops every session whose project is not marked public.

## The judge pass

It reads every session that errored, the most expensive ones and about a tenth of the rest, each once, and writes an
outcome, open threads and next updates. It uses **this machine's own judge profile**: set `YMIR_JUDGE_BASE_URL`,
`YMIR_JUDGE_MODEL` and `YMIR_JUDGE_KEY_ENV` (the name of the variable holding the key), or a `judge:` block in
`config/sessions.yaml` in your home. With no profile the judge is off and the index uses plain rules instead: a failure
that recurs in three or more sessions, or a session that ended on an error, becomes a next update.

## If it does not work

- *Empty panels:* run `ymir sessions scan` first.
- *`no database`:* this machine was asked to write to Postgres and has no `YMIR_SESSIONS_PG_URL`.
- *`the heart did not take the lines`:* check `ssh` to the heart works and its runtime is current. Nothing is lost; the next run sends them again.
- *`julia did not answer`:* `JEV_LOCAL_URL` points at a rail without `julia-1`, or the key is wrong.
- *A tool's sessions are missing:* the scan reads the tool's default folder under your home; a tool you moved is not found.
- *No next updates:* a project needs sessions that joined it. Sessions join by working folder or git remote, through
  the projects cloned on this machine (`ymir projects`).

## CHANGE LOG

- 2026-11-24 — added with plan 368.
- 2026-12-10 — the fleet scanner: `collect`, `ship`, `report`, `score`, `nightly`, `serve` (plan 368, "The build").
- 2026-12-10 — the API's default port is `27431`, a random five-digit number in `10000–32767` (RULES/07 C), not a
  four-digit default.
- 2026-12-13 — Eindri (sindri-plan-368), plan 368: a later night comments on the class's ticket; the scorer's door and
  key are also read from the hoard, with `LLAMA_SWAP_API_KEY` as the key's fallback. Source: the errand brief.
- 2026-12-13 — the same Eindri: the shipped database for the heart (`deploy/compose/sessions-db.yaml`); tickets are filed
  unscored when julia is silent; a seat no longer takes the shared vault's loopback address for its own. Source: the
  helm's answer to the errand's question.
