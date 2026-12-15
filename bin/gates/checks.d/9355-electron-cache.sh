#!/usr/bin/env bash
# electron-download-once — the Electron runtime zip is cached and verified before any curl, retried with
# backoff, and reused from a previous release (plan 436, P-0190 and P-0193).
gate electron-cache "the Electron runtime is downloaded once, from a verified cache, with retries" \
     bash "$ROOT/bin/desktop/tests/test_electron_cache.sh"
