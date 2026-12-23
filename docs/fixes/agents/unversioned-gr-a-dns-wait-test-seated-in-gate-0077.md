## agents · unversioned · 2026-12-23 — Gróa DNS wait test seated in gate 0077

### Why
`test_every_test_runs.sh` refused `test_groa_dns_wait.sh` as an unlisted test. The new gate runs it. (0076 was already `0076-nsr-compliance-job.sh`.) Continues the note `unversioned-gr-a-s-dns-wait-probes-portably-and-has-a-test-pr-1307-r.md`.

### Files
- `bin/gates/checks.d/0077-groa-dns-wait.sh`
