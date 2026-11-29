## records · unversioned · 2026-11-28 — the memory health test parses again

`bin/records/test_mimir_bridge_health.py` carried a byte order mark after its first line, which Python refuses
when it compiles the file. The mark is removed and the file has a header.

### Proof

`python3 bin/records/test_mimir_bridge_health.py`.

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
