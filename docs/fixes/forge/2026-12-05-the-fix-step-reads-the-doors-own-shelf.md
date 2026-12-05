# The fix step reads the merge door's own shelf

**Date:** 2026-12-05 · **Component:** forge (`judge-merge`, its FIX step `rework-spawn`)

## What was wrong

`bin/forge/judge-merge.sh` resolves its state shelf with `hoard_state_dir` (`$YMIR_STATE_DIR`, else
`$YMIR_HOME/state`) and reads the judge's report there. On a NEEDS-REWORK it calls `bin/forge/rework-spawn.sh`, which
resolves its own shelf and **prefers** `BROKK_STATE_OVERRIDE` / `BROKK_DATA_OVERRIDE`. A seat's shell that exports
those sent the fix step to a different shelf: it found no verdict there, exited 0 with "nothing to rework", and
seated nobody. The suite stayed green because every case ran with `YMIR_AUTO_REWORK=off` and none set the overrides.

## The fix

- `judge-merge.sh` resolves its data root too (`hoard_data_dir`) and hands both roots to the fix step explicitly:
  `BROKK_STATE_OVERRIDE` and `YMIR_STATE_DIR` are its own `$STATE`, `BROKK_DATA_OVERRIDE` and `YMIR_DATA_DIR` its own
  `$DATA`. The step now reads the shelf the door just read, whatever the calling shell exports.
- `bin/forge/tests/test_judge_merge.sh` unsets `BROKK_STATE_OVERRIDE`, `BROKK_DATA_OVERRIDE` and `YMIR_DATA_DIR` at
  the top, and case 6b runs one NEEDS-REWORK with the fix step on, a stub spawn road, and a shell that points both
  overrides at another folder. It asserts one worker is seated, that the stub was handed the door's own state and
  data shelf with the brief present, and that the fix step wrote no brief and no attempt count to the other folder.

## Proof

- `bash bin/forge/tests/test_judge_merge.sh`: 82 passed, 0 failed.
- The same suite against the old `judge-merge.sh`: 80 passed, 2 failed ("the fix step seated nobody under an
  overridden shelf", "shelf handed down"), so the case bites.
- `bash bin/forge/tests/test_rework_spawn.sh`: 27 passed, 0 failed.

## Not changed

Another part of the door (the well's memory write) still honours a shell's `BROKK_STATE_OVERRIDE`. That is outside
the fix step and is left as it was.
