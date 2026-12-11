# The Library doors — the session scores and Gróa's update loop, read-only

## What they are

Two JSON doors in Hlidskjalf's House gate for Bilskirnir's Library (plan 259 §15.14). Neither draws a page of its own
and neither changes anything: they carry what the house already records, so the Library has one place to read it.

## The session scores

`ymir sessions serve` (the session scanner, PR #1029) answers the record of every agent session — calls, failures,
each failure's cause class and risk — on loopback only, on the seat that holds its database (the heart). The gate
carries those answers as they are:

```
GET /api/house/sessions                          {serving, port, how?}
GET /api/house/sessions/summary?days=30          calls, failures, the rate, per seat, the error kinds
GET /api/house/sessions/failures?by=seat|project|tool|model|day&days=30
GET /api/house/sessions/classes?days=30          the scores: cause class, failures, mean risk, seats, ticket
GET /api/house/sessions/lessons                  the lessons written from the classes
GET /api/house/sessions/<sid>/timeline?seat=     one session's events, each failure with its cause and risk
```

Only these routes and parameters pass through. Where the scanner is not serving, every route answers **503** with
`serving: false` and how to raise it — never an empty list that would read as "no failures".

The port is `$YMIR_SESSIONS_API_PORT`, else 27431 (the scanner's own default).

## Gróa's update loop

```
GET /api/house/update
```

| Part | What it says | Read from |
|---|---|---|
| `release` | the running release, the one before it, every kept release and whether it is proved, and **when the last flip happened** | `bin/engine/release.sh status`; the `current` link's time |
| `proving` | a `release.sh build`/`prove` running now, a kept release with no proof, and the proof ledger's newest records (on the seat that proves) | the process list; `$YMIR_PROOFS_DIR` |
| `behind` | main's head, the release's sha, and **how many commits behind** — or *not known* (with why), never 0 | `git ls-remote` of the source tree's origin; its history |
| `groa` | each of Gróa's last ticks — start, finish, **seconds**, exit code, the `from → to` it was moving, the guard that stopped it — the last run's steps with their seconds, and the **mean cost** per tick | `$YMIR_HOME/state/groa-agent.log` |

It is remembered for a minute (`behind` for five, and a failure to read main is asked again at once).

## If it does not work

- *"the session scanner is not serving on this seat"* — run `ymir sessions serve` on the seat that holds
  `YMIR_SESSIONS_PG_URL`, and read the doors from that seat's gate.
- `behind.how` says *not known* — main could not be read (the network) or this seat has not fetched main's newest
  commit; the count returns on the next read.

## CHANGE LOG

- 2026-12-12 — the worker of errand Bilskirnir track C, at track F's ask (plan 259 §15.14): written with the doors.
  Fix note: `docs/fixes/hlidskjalf/2026-12-12-the-library-doors.md`.
