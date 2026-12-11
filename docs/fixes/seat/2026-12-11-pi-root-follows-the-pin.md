## seat · unversioned · 2026-12-11 — pi's root names the pin, and stays on it through a flip

### Why

`ymir doctor` read `one-home pi FAIL`: pi's root settings or `.ymir-root` named the working tree. Two code paths let
that happen. `runtime-root.sh` had no `~/ymir-runtime` default (the arm's resolver had one), so a run whose home named
no pin recorded the checkout. And a repoint wrote the release folder the pin resolved to that day, so the next flip left
the config naming an old release. `pi-extensions.test.sh` was also red: one document named a retired path, and the
worktree section judged the machine it ran on (door seated, door first on PATH) instead of the worktree road.

### What changed

- `runtime-root.sh` falls back to a seated `~/ymir-runtime`; what gets written into a root config is the pin's own path.
- `pi-extensions.test.sh` gives its worktree section a scratch seat, prints the failing rows, and can run from an errand
  worktree (it judges the extension tree HEAD carries).
- The retired path is no longer named in the harness-integration asset.

A seat already pointing at its checkout is moved by one command: `bin/seat/runtime-root.sh repoint --only pi`.

### Proof

`bash .agents/tests/pi-extensions.test.sh` passes.

## CHANGE LOG

- **2026-12-11** — written with the change.
