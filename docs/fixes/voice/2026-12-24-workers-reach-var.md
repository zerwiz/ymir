# Workers can reach Vár's seat directly

**Date:** 2026-12-24 · **Component:** voice / agents (`bin/agents/reply.py`, `bin/agents/reply.sh`,
`bin/time/saga-head-core.md`)

**What was wrong.** A worker's answer to a line Vár sent it went through the "rodd" road in `reply.py`: it tried
`rodd-room.sh reply`, which only the arm holder may write, and on that refusal it relayed the answer to the arm
holder's wake queue. Vár's own watcher follows the room, so the worker's answer never reached her; it stayed with the
holder or in the worker's pane. And a worker that finished or got blocked had no one-command way to tell Vár.

**What changed.**

- `reply.py` road `rodd`, when the replier is not the arm holder: it sends the line straight into Vár's room through
  her door — `bin/voice/rodd-arm.sh tell --to rodd --from <origin> "<body>"` — which is the path that wakes her
  window. The arm holder's own `rodd-room.sh reply` path stays first and unchanged. On another machine it goes
  through `bin/fleet/arm-send.sh --to rodd <voice machine> "<origin>: <body>"`.
- New `bin/agents/reply.sh --to-rodd "<one line>"` sends one line to Vár's seat with the caller's own stamped
  origin, for a worker that is done or blocked (or any agent that wants to tell her something).
- `bin/time/saga-head-core.md` (the one worker core) tells every worker about `--to-rodd` and that a reply to a line
  from Rödd already goes to her room on the turn end. `docs/features/rodd-the-voice.md` says the same.

**How it is held.** `bin/agents/tests/test_reply.sh`: a worker's reply to Rödd writes `tell --to rodd` to her door
instead of relaying to the arm; `--to-rodd` sends one line there and refuses an empty one.
