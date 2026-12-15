## notify · unversioned · 2026-12-15 — alarms wake the helm only for real trouble

### Why
Every alert woke the helm, and most were noise (plan 430). `send.sh` now asks one table for each line's tier:
`page` wakes as before, `digest` waits for the morning report, `off` is only counted. The table is the home's
`config/alarm-tiers.yaml`, with `config/alarm-tiers.yaml.example` when a home has none. The default is `digest`.
The "more than 8 events this hour" line is gone: a ninth page waits in the digest with its own words.
`digest.sh` writes the report without a model and sends one wake.

### Files
- `bin/notify/send.sh`
- `bin/notify/tiers.py`
- `bin/notify/digest.py`
- `bin/notify/digest.sh`
- `config/alarm-tiers.yaml.example`
- `bin/notify/tests/test_alarm_tiers.sh`
