# A status read is not a stop: two `set -e` traps in the ear

**Date:** 2026-12-12 · **Component:** snotra · **Found by:** the house's HIGH alarms, repeated for days

## What broke

- `snotra-live.sh status` with no live tail died at its first `cat` of a pid file (`set -euo pipefail`) and rang
  "stopped at line 375". `stop` and `tail` died the same way instead of saying nothing is running. A listening tail
  with no line heard yet also died, on the `grep` for the last line.
- `snotra-bot.sh status` rang "stopped at line 226" for every meeting with no running bot: the reader exits 4, the
  documented answer, and the ERR trap read it as a crash. An empty answer body crashed the JSON read.

## The fix

- A state file that is not there reads as empty (`read_state`), so the door says "not running". A file that is
  there and cannot be read still fails.
- The last heard line is read only when the document exists, and none is not an error.
- The bot's status reader exits with its own code without ringing. An empty answer is not-running (exit 4); an
  answer that is not JSON is a named error (exit 1).

Tests: `tests/test_snotra_live_status.sh`, `tests/test_snotra_bot.sh`.
