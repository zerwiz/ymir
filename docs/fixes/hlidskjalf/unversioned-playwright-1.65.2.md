## hlidskjalf · unversioned · 2026-12-07 — playwright 1.65.1 → 1.65.2

### Why

Dependabot raised the `npm-minor-and-patch` group, which carries `playwright` and its matching
`playwright-core` from 1.65.1 to 1.65.2. Both are upstream patch releases inside the 1.65 line —
no API change, no new engine — so the hall takes the patch rather than letting the browser door
drift a version behind the engine it drives.

### What changed

- `apps/hlidskjalf/package.json` — the dev dependency `playwright` reads `^1.65.2`.
- `package-lock.json` — `node_modules/playwright` and `node_modules/playwright-core` both resolve
  1.65.2, with their tarball URLs and `sha512` integrity values taken from the npm registry; the
  workspace entry for `apps/hlidskjalf` follows.

Nothing else moved: the rest of the group was already current, so the diff is these two packages.

### Proof

- Lockfile integrity matches the registry, checked against both published manifests:
  - `npm view playwright@1.65.2 dist.integrity` →
    `sha512-Bfg9lfUnqknFzjWrvz2GMckl656TWYwDHiR+T8MQK1V+Sp1D+ODuxpcsnMQ31BYH+LBiKs6kXRMInesqO8F41w==`
  - `npm view playwright-core@1.65.2 dist.integrity` →
    `sha512-aHu9F46Mx5ha9iiB+VLZMUUtex3PBw4am9MHptc0IXaJhz++6YXsH96eEyThwCwMkIUiB8TdZcwXqnb3xKDzmA==`
  Both strings appear verbatim in `package-lock.json`.
- The tree stays green: this is a patch bump of a dev dependency used only by the seat's browser
  door, and the full gate suite runs on the pull request.

### Files

- `apps/hlidskjalf/package.json`
- `package-lock.json`

## CHANGE LOG

- **2026-12-07** — written on the pull request's own branch, at the reviewer's request on #1017:
  the bump had its diff but no record under `docs/fixes/hlidskjalf/`.
