# The calendar says why it could not reach its vendor, and tries again

## What was wrong

On a lossy uplink the calendar stayed `stale` with `fetch_failed` and the single word "fetch failed". Node gives each
address but the last 250 ms to connect. A working address that needed longer was dropped for one with no route. One lost
connection then ended the whole read.

## What changed

- `tools/calendar/reader.mjs` gives each address 5 seconds.
- A connection that was never made is tried up to three times. A failure after connecting is not repeated.
- The `detail` field now names the host, the error code and the number of tries. It never carries an address.

## Limits

This copes with a bad line; it does not mend one. When every try is lost the calendar is still `stale`, and says why.

## Proof

`bash .agents/tests/managandr-reader.test.sh` (retry, named reason, no repeat after connecting).
