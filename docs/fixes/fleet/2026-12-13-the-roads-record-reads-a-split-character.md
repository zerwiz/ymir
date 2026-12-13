# The roads record reads a probe line cut mid-character

**Date:** 2026-12-13 · **Component:** fleet · **Found by:** the head's "fleet roads: RED" line, still reading a
measurement from 00:00 at 13:30. `bin/fleet/fleet-status.sh` crashed in `roads_record.py` with `UnicodeDecodeError:
'utf-8' codec can't decode bytes in position 130-131: invalid continuation byte`.

## What broke

Each seat's probe line carries Gróa's last outcome, cut with `cut -c1-70`. Over a plain ssh session a seat runs in
the C locale, where `cut -c` counts bytes, so a Norse letter (two bytes in UTF-8) can be cut in half. `read_probes`
opened every probe file as strict UTF-8. One split character raised, the whole record was never written, and the
fleet line, Landviði's Fleet app and the head all kept a stale verdict.

## The fix

`read_probes` reads each probe file with `errors="replace"`. A split character becomes one replacement mark in that
seat's text, and every seat's road is still recorded.

## Test

`bin/fleet/tests/test_roads_record_bytes.sh`: a probe ending in half a character. 3 of 3 pass; main's copy fails 3.
