## hlidskjalf · 2026-11-30 — dependabot takes Capacitor to 6.2.4 and the React types to 19.3.3

### Why

PR #985 (dependabot, the npm minor-and-patch group, 5 updates) carried no fix note, and every change owes one.

The reason to take the bump is Capacitor 6.2.4. Its release hardens the internal file, content and HTTP proxy
routes, and stops an Android crash on content proxy paths that cannot be resolved.

### What changed

| package | was | is |
|---|---|---|
| `@capacitor/android` | `^6.2.3` | `^6.2.4` |
| `@capacitor/core` | `^6.2.3` | `^6.2.4` |
| `@capacitor/ios` | `^6.2.3` | `^6.2.4` |
| `@capacitor/cli` | `^6.2.3` | `^6.2.4` |
| `@types/react` | `^19.0.0` (locked at 19.3.0) | `^19.3.3` (locked at 19.3.3) |

The lockfile carries two more changes besides the five bumps:

- The lock's root version catches up from `0.2.0` to `0.2.1`, the version the root `package.json` already declares.
- The orphan `messageformat` entry is pruned. Nothing in the lock depends on it. It is left over from the
  Sessrumnir split: its one dependent, `i18next-cli`, left with that app, and a later gathered merge brought the
  bare entry back.

### Proof

Both were run on the branch at the dependabot commit:

- `npm install --package-lock-only` reports `up to date`, exits 0 and leaves the tree unchanged.
- `cd apps/hlidskjalf && npx tsc --noEmit` exits 0, after `npm ci`.

No native Android or iOS build was run.

### Files

- `apps/hlidskjalf/package.json`
- `package-lock.json`
