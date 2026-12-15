## time · unversioned · 2026-12-14 — the drain receipt skips forced acks

### Why
The judge's item on #1188 (`2e7f4fa55`): `ack <wid> --force` added the forced queue line to `$_list`, and
`drain_receipt "$_list"` then recorded RECEIVED for a wake that was never printed whole. A veil went from
UNRECEIVED to RECEIVED on a wake nobody had read, contradicting "the drain is the receipt".

### Files
- `bin/time/saga-wake-drain.sh` (the ack-by-id path: `_rec_list` holds only the record hits)
- `.agents/tests/saga-wake-drain-classes.test.sh`

### What
The record hits (`_hit`, the lines the last drain printed whole) are collected in their own temp file, `_rec_list`,
which is the only file passed to `drain_receipt`. `consume_lines` and the record cleanup still take the full
`$_list`, so a forced ack still drops the wake and writes its Runes line, and the record-hit check still refuses a
second ack. A forced line is dropped but never receipted.

### Verified
`saga-wake-drain-classes` 39 passed, 0 failed (new case: queue a veil'd wake, do not drain, `ack <wid> --force`, the
veil stays UNRECEIVED) · `test_veil` 33/0 · `test_veil_reaches_the_arm` 27/0.
