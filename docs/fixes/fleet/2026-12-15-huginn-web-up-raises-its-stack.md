# Huginn's web door raises its stack and SearXNG (2026-12-15)

**What broke (plan 444, P-0149).** `bin/fleet/huginn-web.sh up` refused a Firecrawl checkout that had no compose
override carrying `restart: unless-stopped` and a `ymir.owner` label, and never raised the missing SearXNG
container, so `huginn` stayed owed for ever.

### What changed

- `bin/fleet/huginn-web.sh up` writes `docker-compose.override.yml` in the main checkout (every service gets
  `restart: unless-stopped` and `ymir.owner`) when it is absent, and raises SearXNG through
  `bin/voice/search-ensure.sh ensure` when the container is missing.

Test: `bin/fleet/tests/test_huginn_web_up.sh`.
