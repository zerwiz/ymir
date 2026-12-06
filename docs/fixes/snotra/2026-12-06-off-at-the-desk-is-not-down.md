# Off at the desk is not down: the meeting bot and the tunnels check honour the switch

**Date:** 2026-12-06 · **Component:** snotra, records · **Found by:** the operator, reading two days of alarms

## What broke

- The operator switched Meetings (Vexa) and the Board off at the Gimlé desk on 2026-12-04. Nothing outside
  the desk knew. `snotra-bot.sh` died at line 81 on every beat (`docker exec` into a stopped engine under
  `set -euo pipefail`), and `gimle-tunnels-check.sh` counted the board as failing every quarter hour.
- The operator: "it should give warnings if it is on but down, not if I turn it off and things are down."

## The fix

- The desk's switch (`gimle-svc stop NAME`, Gimlé) now leaves a mark in the switch dir
  (`GIMLE_SWITCH_DIR`, else `~/.local/state/gimle/switched-off/<name>`); `start` clears it.
- `snotra-bot.sh`: a stopped engine with Meetings switched off stands down with exit 0. A stopped engine
  that is NOT switched off is a named fault ("stopped but not switched off"), no longer a crash at line 81.
- `gimle-tunnels-check.sh`: a surface whose host is the url of a switched-off desk service reads OFF and is
  not counted as failing. The new column sits before `criticality`, because `read` with a tab IFS folds an
  empty field.

Tests: `systems/snotra/tests/test_bot_switched_off.sh`, `bin/records/tests/test_tunnels_switched_off.sh`.
