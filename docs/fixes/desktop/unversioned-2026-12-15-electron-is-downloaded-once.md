## desktop · unversioned · 2026-12-15 — the Electron runtime is downloaded once, from a verified cache

### Why
Every release build downloaded the ~100 MB Electron zip again with a 300 s curl cap, while `~/.cache/electron`
already held the same version (P-0190). Two builds at once saturated the line, both hit the cap, and the release
build stopped at step 14 twice — so the pin could not move to main (P-0193). A download that is repeated and
capped is a build that fails for a reason the machine already had the answer to.

### What changed
`electron_fetch_runtime` now, in order:
1. a zip in `ELECTRON_CACHE` (default `~/.cache/electron`), found flat or in the `@electron/get` hash layout, and
   verified with `unzip -tq` before it is trusted — no network, therefore no timeout at all;
2. the same version already unpacked by the pin or a previous release (`YMIR_RUNTIME_DIR`, `releases/*`) — copied,
   no network;
3. a download: `ELECTRON_FETCH_ATTEMPTS` (3) tries with doubling backoff (`ELECTRON_FETCH_BACKOFF`), each attempt
   capped by `ELECTRON_FETCH_MAX_TIME` (900 s, never a fixed 300 s), verified with `unzip -t`, and then STORED in
   the cache so the next build downloads nothing.
`ELECTRON_CACHE` now replaces the default directory (the @electron/get meaning) instead of adding to it.
`fetch_electron_zip` takes the same cached-zip road.

### Files
- `bin/desktop/electron-lib.sh`
- `bin/desktop/tests/test_electron_cache.sh`

### Proving it
`bash bin/agents/build-nice.sh -- bash bin/desktop/tests/test_electron_cache.sh` — a fake cache, a fake zip and a
curl shim: a cached zip never calls curl, a corrupt one is refused, a download is stored, a failed one is retried
(twice), the cap is `ELECTRON_FETCH_MAX_TIME`, and a previous release of the same version is copied with no network.

## CHANGE LOG

- 2026-12-15 — Sindri (errand fix-plan-436), plan 436. Source: P-0190 and P-0193, and the release build that stopped
  at step 14 on 2026-12-15.
