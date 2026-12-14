# Rödd's confirmed commands run again, and she reads the arm holder's fresh answer

**Date:** 2026-12-14 · **Component:** voice

**What was wrong.**

- The confirm gate matched the second call to the first word for word. The voice model rewords a long command
  between its two calls. The refusal did not remember the new wording, so every later confirm was refused too.
- A question never expired. The word "False" counted as a confirm.
- `hear_from_arm` read the oldest unread lines first. It showed handover notices as answers.
- No holder's answer was written into the room by itself (see the note of the same date under `agents`).

**What changed.**

- Each asking hand (`bash`, `edit`, `mcp`, `hand_over`, `research`) remembers what was asked. `confirm=true` alone
  runs exactly that. A call naming something else is refused and told how to proceed.
- A yes counts for 10 minutes (`YMIR_VOICE_CONFIRM_TTL_S`) and runs once.
- `hear_from_arm` reads everything unread, drops handover notices and lines older than the question, and with no
  host reads every machine asked in the last day.
- The wake drain tells the holder that Rödd hears only the room.

**Limit.** The gate cannot hear. The spoken yes reaches it only as the model's `confirm=true`.

**Proved.** `bin/voice/tests/test_voice_confirm_hearback.sh` (8 of its checks fail on the code before this change).
