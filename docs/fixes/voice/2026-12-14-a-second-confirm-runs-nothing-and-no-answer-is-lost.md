# A second confirm runs nothing again, and no answer is consumed unspoken

**Date:** 2026-12-14 · **Component:** voice

**What was wrong** (the reviews of #1204 and #1231).

- A second confirm could run an mcp call again with empty args, seat a second worker with an empty task, or run a
  step again after a second yes in the same errand.
- `hear_from_arm` read the whole room, then dropped answers older than the latest question and beyond `count`.

**What changed.**

- What ran is appended to the errand's record, follow-ons too. A confirm with no waiting question runs only a whole
  action that has not run.
- `hear_from_arm` keeps the earliest waiting question as the floor and takes no more than `count` at a time.

**Proved.** `bin/voice/tests/test_voice_confirm_hearback.sh`.
