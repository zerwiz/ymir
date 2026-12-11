## agents · unversioned · 2026-12-11 — the fleet claims listing is cached for a minute

### Why
Measured 2026-12-09: the hall redraws its Work panel every minute, and each redraw runs `claim.sh list --fleet`, which
pulls the home and prints every seat's claims. With a dozen pull requests open, that reached 1536 processes in one
sample and 1674 forks a second on an 11 GB box. The fix was made by hand on the runtime pin that night and never
reached main. The pin therefore differed from its commit, and the nightly updater (Gróa) refused to move it (exit 4,
2026-12-11 04:24), so the pin stayed 15 commits behind.

### What changed
`bin/agents/claim.sh list --fleet` keeps its output for 60 seconds (`YMIR_CLAIMS_CACHE_SECONDS`; `0` turns it off).
Only the read is cached: take, release, heartbeat and `--all` never are. Two faults in the pin's hand edit are mended:
- the cache file is keyed by the home it read, so a test on a fake home never reads the live fleet's listing;
- the cache is skipped while `CLAIM_NOW` fakes the clock, and its age is read from the real clock.

The file lives in the user's runtime directory (`XDG_RUNTIME_DIR`, else `TMPDIR`), and a symlink or a file owned by
someone else is never read. Its age falls back to BSD `stat -f %m` where GNU `stat -c` is missing.

### Proof
`bash tests/test_claims_ledger.sh`: 31 passed, 0 failed (five new: the cache is written, a second read inside the
minute is cached, `YMIR_CLAIMS_CACHE_SECONDS=0` and `CLAIM_NOW` read fresh, each home keeps its own cache).

### Files
- `bin/agents/claim.sh`
- `tests/test_claims_ledger.sh`

### CHANGE LOG
- **2026-12-11** — forseti (heart PR loop): carried the pin's hand edit into main, with the two mends above.
