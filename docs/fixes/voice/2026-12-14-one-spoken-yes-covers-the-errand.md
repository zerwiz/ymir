# One spoken yes covers the whole errand, and two confirms run once

**Date:** 2026-12-14 · **Component:** voice

**What was wrong.**

- The confirm gate took one yes per call. A piece of work with five steps asked five times.
- Two confirms arriving together could both read the waiting question and run it twice.

**What changed.**

- Each asking hand (`bash`, `edit`, `mcp`, `hand_over`, `research`) takes `errand`, a short name for the whole piece
  of work. The confirm opens a grant under that name; later calls naming it run without asking.
- A grant lasts 30 minutes from the yes (`YMIR_VOICE_GRANT_TTL_S`). Another name asks once. A call that names no
  errand asks, as before.
- The doors' own refusals (force-push, secrets, `sudo`, …) stand under a grant, and `edit` cannot write the yes record.
- The waiting question is read and cleared under a file lock, and a second confirm of the same action does not run.

**Limit.** The gate cannot hear. The yes, and the errand's name, reach it only as the voice model's words.

**Proved.** `bin/voice/tests/test_voice_confirm_hearback.sh`.

**Mended after review.** A second confirm could run an mcp call again with empty args, seat a second worker with an
empty task, or run a step again after a second yes. What ran is now appended to the errand's record, and a confirm
with no waiting question runs only a whole action that has not run. `hear_from_arm` consumed answers it never spoke
(#1204): it now keeps the earliest waiting question as the floor and takes no more than `count` at a time.
