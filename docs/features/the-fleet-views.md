# The fleet views — workers, loops and seats in one shape

## What it is

Three read-only views of the fleet, served by Hlidskjalf's gate. Each one is a small panel in the hall. The same JSON
is what Landviði's Workers, Loops and Fleet apps read, so the hall and Landviði always show the same truth.

| View | Route | Reader | Panel |
|---|---|---|---|
| The workers board | `GET /api/views/workers` | `bin/agents/workers-board.py --json` | Fleet page · *Workers · panes and errands* |
| The review queue for scheduled runs | `GET /api/views/loops` | `bin/time/nornir-status.py --json --tail 12` | Cron page · *Review queue · Nornir runs* |
| The fleet registry | `GET /api/views/fleet` (add `?probe=1` to ask every seat now) | `bin/fleet/fleet-registry.sh` | Fleet page · *Fleet registry · every seat* |

Nothing here collects anything new. Every value comes from a record or a door the house already keeps, and each
field below names its source.

## What you need

- Ymir, with the hall raised (`ymir raise`).
- For the workers board: herdr, and the errand ledger in the home's state (every Eindri launch writes it).
- For memory, swap and units down: Himinbjörg on that seat (`bin/apps/apps.sh install himinbjorg`). Without it those
  fields read `unmeasured`.
- For other seats: a road to them (`bin/fleet/fleet-status.sh` measures it).

## Do it

```bash
python3 bin/agents/workers-board.py --toon      # the workers board at a terminal
python3 bin/time/nornir-status.py --json --tail 12
bin/fleet/fleet-registry.sh --probe --toon      # every seat, asked now over its road
curl -s 127.0.0.1:3889/api/views/fleet?probe=1  # the same JSON the panels read
```

## The rule for a value that was not read

A value whose source could not be read is the string `"unmeasured"`. A value that does not exist is `null` (no pane,
no PR yet, never run). An unread number is never drawn as `0`. When a reader fails as a whole, the route answers
`{"view": "<name>", "version": 1, "error": "<why>"}`, and the panel says it did not answer.

## The shapes (version 1)

Every view carries `view` and `version`. A new field may be added within a version; a field is never renamed or
removed without raising `version`.

### `/api/views/workers`

Query: `since_hours` (default 48, at most 720): how long a finished errand stays on the board. An errand that is still
open, or held by a live pane, stays regardless.

```json
{
  "view": "workers", "version": 1, "machine": "<seat>", "measured_at": "<UTC>", "since_hours": 48,
  "sources": {"connector": "read|no answer", "herdr": "read|absent|no answer", "errands": "read|unmeasured"},
  "counts": {"workers": 0, "live_panes": 0, "working": 0, "blocked": 0, "open_errands": 0, "with_pr": 0},
  "groups": [{"machine": "<seat>", "project": "<repo name>|unmeasured", "ids": ["<worker id>"]}],
  "workers": [{
    "kind": "errand|pane", "id": "<errand id>|pane:<pane id>", "machine": "<seat>",
    "project": "<repo name>|unmeasured", "project_path": "<path>|null",
    "pane": "<herdr pane>|null", "pane_state": "working|idle|blocked|done|unknown|shell|gone|null",
    "harness": "pi|claude|…|unmeasured", "model": "<model>|null", "role": "<role>|null",
    "status": "<the errand's last claim word: working|done|failed|…>", "claim": "<last claim line>|null",
    "task": "<one line>|null", "task_from": "brief|prompt|id|null",
    "tool": "<last tool call>|unmeasured|null", "tool_at": "<UTC of the session file>|null",
    "worktree": "<path>|null", "worktree_exists": true, "branch": "<branch>|unmeasured|null",
    "pr": {"number": 42, "repo": "<owner/repo>|null", "url": "<url>|null"},
    "launched_at": "<UTC>|null"
  }]
}
```

Sources: the live panes come from the `/api/agents` connector (`bin/desktop/hlidskjalf-agents.sh`), and its
pane-to-errand match. The errands come from the ledger, `<state>/<id>.meta` and `<id>.status`. The tool is the last
tool call in the agent's own session file, which herdr names. It is the *last* tool, not a live one: read it with
`pane_state` and `tool_at`. The branch comes from git in the worktree. The PR is the newest PR URL or `PR #n` in the
errand's claims. The project is the origin's repository name. `shell` is a pane whose agent has exited; `gone` is a
pane the ledger names that herdr no longer lists.

This is one machine. For the fleet, Landviði runs the same reader on each seat over its road and merges by `machine`.

### `/api/views/loops`

The Nornir status resolver's answer (`bin/time/nornir-status.py`, plan 365), with the review queue's facts on every
job:

```json
{
  "view": "loops", "version": 1, "self": "<seat>", "needs": 2, "counts": {"RAN": 15, "FAILED": 1},
  "seats": {"<seat>": {"reachable": true, "running": true, "log": "<path>"}},
  "jobs": [{
    "gate": "<role>", "at": "06:00|@every:15|@hourly:05|@daily", "dow": "Mon,Wed|", "cmd": "<command>",
    "owner": "<seat>", "status": "RAN|ELSEWHERE|MOVED|DUE|IDLE|LATE|FAILED|DOWN|DARK|UNREAD",
    "detail": "<one line>", "next": "<the next step for a person, or empty>",
    "last_run": "<UTC>|null", "last_fail": "<UTC>|null",
    "exit_code": 0, "note": "<the run's first output line>|null", "next_run": "<UTC>|null",
    "log_tail": ["<the last run's own lines>"], "log_where": "<log path>|<seat>'s own log"
  }]
}
```

`exit_code` is the exit of the last finished run: a number, `null` if the job has never run, or `"unmeasured"` when the
owning seat is dark or its runtime is too old to report a clean run's exit. `log_tail` is read only from this seat's
own log. A job another seat owns has `log_tail: null`, and `log_where` names where it is kept. `next_run` is reckoned
from the job's own schedule and its seat's clock.

### `/api/views/fleet`

Without `probe=1`, this seat is read now and every other seat comes from the last roads record (`fleet-status.sh`).
With `probe=1`, each seat that has a road is also asked now, read-only, in parallel, up to 8 s each. The answer is
cached for 60 s.

```json
{
  "view": "fleet", "version": 1, "from": "<seat>", "measured_at": "<UTC>", "roads_measured_at": "<UTC>|null",
  "counts": {"seats": 9, "probed": 2, "no_road": 4},
  "seats": [{
    "seat": "<name>", "roles": ["heart"], "state": "up|dark|unmeasured", "gpu": null,
    "this_machine": false, "declared": true, "probed": true, "why": "<why it was not read>|null",
    "road": {"kind": "local|tailnet|tailnet-userspace|none|unmeasured", "why": "<reason>|null", "measured_at": "<UTC>"},
    "record_measured_at": "<UTC of the roads record>|null",
    "arm": {"state": "held|vacant", "holder": "<seat name>|null", "role": "<role>|null"},
    "pin": {"commit": "<sha>|unmeasured", "age": "<age>|null", "kind": "release|checkout|null",
            "behind": 3, "behind_of": "origin/main <sha> here"},
    "load": "1.32/8|unmeasured",
    "memory": {"pct": 53, "detail": "<used of total>", "tone": "|amber|red"}, "swap": {"pct": 100, "detail": "…", "tone": "red"},
    "memory_why": "<why not read>|null",
    "workers": {"live": 15, "working": 2, "blocked": 0},
    "units_down": {"count": 2, "of": 59, "source": "himinbjorg|systemd failed units, roads record"},
    "units_why": "<why not read>|null",
    "canary": {"green": true, "at": "<UTC>", "links": 14, "broken": ["<what broke>"]}
  }]
}
```

Any of `arm`, `memory`, `swap`, `workers`, `units_down` and `canary` may be the string `"unmeasured"`.

Sources: the road, the pin's commit, the load and the failed units come from the roads record. The arm comes from the
seat's own `bin/voice/rodd-arm.sh who`. *Behind* is counted here, from the seat's pin to this machine's `origin/main`.
Memory, swap and units down come from Himinbjörg's doors on the seat (`/doors/host`, `/doors/services`, plan 370).
Live workers come from the seat's own herdr panes. `state` and `gpu` come from the registry, as
`registry-check.sh derive` wrote them. The canary is the seat's own last cycle (`<state>/canary/latest.json`,
plan 392).

### What the Decisions, Reviews and Plans apps read (added 2026-12-12)

Landviði's second three apps (plan 406 §3.8) read doors that already existed, with three additions:

| Door | Gives | Added |
|---|---|---|
| `/api/pending` | everything waiting on the operator | each decision carries `id`, `question`, `recommend`, `why` and `decision_kind`; each wake carries `line` (its line in the queue) and `text` (the whole line) |
| `/api/reviews` | Glitnir's open PRs across every watched project | a card the judge has seen carries `verdict`: `result` (`APPROVE`, `PASS`, `NEEDS-REWORK`, `REFUSE`, `none`, `unread`), `items`, `head`, `stale` (the PR moved past the judged head), `at`, `file` |
| `/api/plans?scope=all` | every plan on every shelf the registry names, from `bin/records/plans-state.sh` | `state` with its `evidence`, `realm`, `project`, and `library`: the plan's path for Bilskirnir's Library (`#library=<library>`), empty for a plan kept in a project's own repository |

The verdict is read from `<state>/eindri-reports/`, the judge's own files: `pr-<owner>--<repo>-<n>-review.md` first,
then the older `pr-<n>-review.md` only when its text names that repository (or names none and the repository is
Ymir's own). A seat sees the verdicts written on it; the heart's judge writes on the heart.

## Notes and limits

- Read-only. No route here acts on a pane, a loop or a seat. Acting stays with the existing tools behind the arm.
- The halls stay on loopback. Another seat is read over its existing road, never through a tunnel to its hall.
- The workers board shows this machine only. A remote seat's board is that seat's own reader, run over its road.
- *Last tool* is read from the session file's tail, so a very long last message may hide an earlier call.
- `ymir sessions` (plan 368) is the history of sessions and their failures. This board is the work standing now.
  `/api/reviews` (Glitnir) is the review state of every PR; a worker's PR links there.

## CHANGE LOG

- 2026-12-11 — added: plan 395 items 17–19, as plan 406 §10.4 asks (Ymir's side of Landviði).
- 2026-12-12 — added: the three doors Landviði's Decisions, Reviews and Plans apps read (plan 406 §3.8, §10.5).
