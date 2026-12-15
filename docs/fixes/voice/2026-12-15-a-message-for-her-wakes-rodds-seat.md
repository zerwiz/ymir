# A message for Rödd wakes her seat

**Date:** 2026-12-15 · **Component:** voice

**What was wrong.** The arm holder is woken from its wake queue. Rödd's answers land in each arm's room
(`<state>/rodd/room.jsonl`), and nothing watched it. She read a room only when the operator asked her to, so a
line written for her sat there unheard.

**What changed.**

- `bin/voice/rodd_wake.py` follows the room on this machine and on every fleet host (the fleet registry's ssh road).
- The toolbox serves `GET /wake`: which machine, who and when, never the words. `?ack=N` clears a notice.
- The window half is in the Rödd app (`patch/wake.js` in its own repository): it hands her one notice when her
  session is quiet, and she reads the room with `hear_from_arm`.
- A turn a wake starts may only read. The toolbox refuses every other tool until the operator speaks, because a room
  line is another agent's text and a tell from her seat is signed as his.
- `rodd-arm.sh tell --to rodd` puts a line in her room. `hear_from_arm` with no host also reads the machines that
  woke her.

**Limits.** Her window must be open with a live session. With no session it says a message is waiting and tells her
when one opens. It never opens the microphone by itself. An open window needs a restart to get the new toolbox and face.

**Proved.** `bin/voice/tests/test_rodd_wake.sh`. Live on the heart, headless window and the real engine: a line by
`tell --to rodd`, by the arm holder's `rodd-room.sh reply` and by `arm-send.sh --to rodd` each made her call
`hear_from_arm` and say it, and a line in another machine's room did the same over ssh.
