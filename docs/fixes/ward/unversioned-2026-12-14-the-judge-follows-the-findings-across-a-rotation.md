## ward · unversioned · 2026-12-14 — the judge follows the findings across a rotation

Garmr's judge (`bin/ward/garmr/brain.py`, run every minute by `garmr-brain.timer`) kept its place in
`findings.jsonl` as a bare byte offset. The hound rotates that file at `hound.max_bytes` (5 MB):
`common.rotate` moves it aside and the next write starts a new, empty file. After a rotation the saved
offset pointed past the end of the new file. The judge seeked there, read nothing, and saved the same
offset again. The new file is rotated at the same cap, so it never grows past the offset: from the
first rotation on, the judge judged nothing, and no HIGH finding was ever spoken (plan 98, measured
2026-12-14).

### What changed

| file | change |
|---|---|
| `bin/ward/garmr/brain.py` | The offset file now holds `{"inode": …, "offset": …}`. When the live file has another inode, the judge reads the rest of the rotated file (found by its inode among the rotated siblings), then the new file from byte 0. An offset past the end of the file (the old bare-integer format) starts the live file again from 0. Only complete lines are consumed, so a line the hound is still writing waits for the next pass. A pass judges at most `hound.judge_batch` lines (default 2000, `--max-lines` overrides), so the first catch-up after this fix is bounded. |
| `bin/ward/garmr/brain.py` | A findings path the judge may not read now says `permission denied` and exits 1, instead of the false `no findings yet — the hound has not written any`. A blind judge must not read as a quiet one. |
| `tests/test_garmr_brain_rotation.py` | New. Drives `brain.main()` with the door stubbed: a finding written after a rotation reaches the judge, the old file's last tail is not lost, nothing is judged twice, an old bare offset restarts, a half-written line waits, and a bounded pass leaves the rest. |

### Proof

```
python3 tests/test_garmr_brain_rotation.py
```

On this change: `Ran 4 tests — OK`. On main's `brain.py`: `FAILED (failures=3, errors=1)`, the
first being `AssertionError: 'proc21' not found in [] : a finding written after the rotation never
reached the judge`.

### Pre-existing, not caused by this change

`.agents/tests/garmr.test.sh` reports the same 6 failures on `origin/main` as on this branch:
`sensitive path` (path was not hashed), `notify send`, `notify priority`, `notify token`, `ntfy send`
(ntfy refused: connection refused) and `ntfy auth`. They concern the redactor and the pocket
notifier, not the judge's reading, and are left for their own fix.

### Still open

On a seat where `/var/log/ymir` is root-only (mode 0700), the judge runs as the operator and cannot
read the findings at all. This change makes that loud; who may read the findings directory is a
security choice, filed as a decision rather than made here.
