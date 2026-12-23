## agents · unversioned · 2026-12-23 — Gróa waits for DNS before updating the apps and skips quietly when offline

### Why
Gróa's apps.sh update --all ran before the network was up and raised a false failed-apps alert. groa-update.sh now waits up to 90 s for DNS, then runs the update; if still offline it skips quietly with no alert.

### Files
- `bin/agents/groa-update.sh`
The probe is portable: getent where it exists, otherwise dscacheutil (macOS), host or nslookup; with no resolver tool the update runs rather than skips (a Darwin seat used to wait 90 s and skip every night). Tries and pause are overridable (YMIR_GROA_DNS_TRIES, YMIR_GROA_DNS_WAIT).
- `bin/gates/tests/test_groa_dns_wait.sh`
