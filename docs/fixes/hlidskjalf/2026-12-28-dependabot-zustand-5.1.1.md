## hlidskjalf · 2026-12-28 · dependabot — zustand 5.1.0 → 5.1.1

### Why

Dependabot raised the `npm-minor-and-patch` group, which carries `zustand` in the Hlidskjalf app
from 5.1.0 to 5.1.1. It is an upstream patch release inside the 5.1 line that fixes persist
hydration, with no API change, so the hall takes the patch rather than drifting behind the
store library it uses.

### What changed

- `apps/hlidskjalf/package.json` — the dependency `zustand` reads `^5.1.1`.
- `package-lock.json` — the workspace entry follows, and `node_modules/zustand` resolves 5.1.1
  with its tarball URL and `sha512` integrity value taken from the npm registry.

Nothing else moved: the rest of the group was already current, so the diff is these two files.

### Proof

- Lockfile integrity matches the registry:
  - `npm view zustand@5.1.1 dist.integrity` →
    `sha512-gFaQOZA92bF7cdh3zdiL66Xu3tXPqiSTzCmQBUYqGwwOaEUX+khKyJfY4mSauIOuZ2fJ7f02roWTGBFwa5a0cg==`
  This string appears verbatim in `package-lock.json`.
- `npm ci` — exit 0; `node_modules/zustand` installs 5.1.1.
- `npm run typecheck` (`tsc --noEmit`) in `apps/hlidskjalf` — exit 0.

### Files

- `apps/hlidskjalf/package.json`
- `package-lock.json`

## CHANGE LOG

- **2026-12-28** — written on the pull request's own branch, at the reviewer's request on #1327:
  the bump had its diff but no record under `docs/fixes/hlidskjalf/`.
