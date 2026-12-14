## ward · unversioned · 2026-12-14 — the week's memory, in prose

### Why

The memory ledger kept a sample every five minutes, but nobody could read a week of it (plan 409 §4.5).

### What changed

`bin/ward/box-watch.py letter` reads the last seven days of this seat's ledger, the compressed week included. It writes
short prose: the ten programs with most memory and most CPU, what grew by 50 MB or more, and what is over its budget. A
restart does not count CPU backwards. It sends nothing.

Five more units declare a budget in `config/units.yaml` (`gna-desk`, `mcp-gateway`, `ratatoskr-relay`, `door-ward`,
`ymir-canary`), set at two to four times the size measured at rest over seven days on a dev seat. No ceiling is written:
`units.sh ceilings` stays a dry run.

### Test

`bash bin/ward/tests/test_box_ledger.sh`
