## agents · unversioned · 2026-12-23 — Gróa's DNS wait probes portably and has a test (PR 1307 rework)

### Why
The DNS probe used `getent`, which macOS lacks, so every Darwin seat waited 90 s and skipped the apps update though online. The probe is now getent where present, else dscacheutil (macOS), host or nslookup; with no resolver tool the update runs rather than skips. Tries and pause are overridable (`YMIR_GROA_DNS_TRIES`, `YMIR_GROA_DNS_WAIT`). Continues the note `unversioned-gr-a-waits-for-dns-before-updating-the-apps-and-skips-qu.md`.

### Files
- `bin/agents/groa-update.sh`
- `bin/gates/tests/test_groa_dns_wait.sh`
- `bin/gates/checks.d/0077-groa-dns-wait.sh` (the gate that runs the test, so `test_every_test_runs.sh` lists it)
