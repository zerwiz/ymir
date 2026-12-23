#!/usr/bin/env bash
# groa-dns-wait — Gróa waits for DNS before updating the apps, skips quietly offline, and probes without getent on macOS.
gate groa-dns-wait "Gróa waits for DNS before updating the apps, skips quietly offline, and probes without getent on macOS" \
     bash "$ROOT/bin/gates/tests/test_groa_dns_wait.sh"
