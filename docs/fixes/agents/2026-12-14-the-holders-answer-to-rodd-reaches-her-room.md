# The arm holder's answer to Rödd reaches her room

**Date:** 2026-12-14 · **Component:** agents

**What was wrong.**

- The turn-end road skipped every line of the operator's own, Rödd's among them. So nothing answered her unless the
  holder ran `rodd-room.sh reply` by hand.
- The Claude Code Stop hook detached before it proved its pane. Detached, it could prove none, so it could not act
  for the arm's pane.

**What changed.**

- `reply.py` records a Rödd wake as owed. The holder's turn-end answer is written into that machine's room.
- `reply-back.sh` proves the pane before it detaches and passes it on.
- `rodd-room.sh` accepts the reply door when it carries the arm's own pane. A reply written by hand is noted, so the
  hook does not write it twice.

**Proved.** `bin/voice/tests/test_voice_confirm_hearback.sh`, `bin/agents/tests/test_reply.sh`.
