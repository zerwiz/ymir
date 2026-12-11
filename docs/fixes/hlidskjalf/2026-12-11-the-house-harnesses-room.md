# The House gate's Harnesses room: the harness CLIs on every seat, and their update

**Component:** hlidskjalf · the House gate · bin/seat (the harness CLI door) · the harness descriptors

## What was missing

Plan 259 §15.8: *"Update the harness CLIs from the app"* stood as **partly**: Gróa updates Ymir and refreshes
the harness extensions, and `bin/engine/hermes-ensure.sh` installs one harness, but nothing said which version
of each harness CLI a seat runs, which road installed it, or updated one — and on this platform the same tool
can sit in two places (a mise shim and a global npm copy).

## What changed

- **`bin/seat/harness-cli.sh`** (new door, with its card): `versions [--json]`, `update <harness>`,
  `seats [--json]`, `update <harness> --seat <name>`. It reads the descriptors' `cli:` blocks, finds where each
  binary really lives (pi through `bin/model/catalog.sh --which-pi`, then past its door script), names the road
  (mise · npm · its own updater · absent), reads the version and the newest (mise or npm), and updates by that
  road only, run from `$HOME`. Another seat is reached through `bin/fleet/road-lib.sh` and runs its own pinned
  copy.
- **The five harness descriptors** (`pi`, `claude`, `codex`, `opencode`, `hermes`) gain a `cli:` block: a label,
  the version command, the harness's own updater, and the npm package and mise tool where they apply.
- **The Harnesses room** (`server/house/rooms/50-harnesses.ts`, `src/gates/house/Harnesses.tsx`): one table per
  seat; an update answers only after every seat is read again, so the new version is on screen at once.

## Proof

- `bash bin/seat/tests/test_harness_cli.sh`: 12 passed — scratch descriptors and a stand-in harness: versions and
  roads, an update through the harness's own updater run from HOME, the new version read back, an absent harness
  and one with no `cli:` block refused, and all five real descriptors carry their block.
- `bun test server/house/ tests/house-cloth.test.ts`: 48 pass. `npx tsc --noEmit`: clean.
- On this seat: Claude Code 2.1.345 by mise (2.1.346 out), Codex 0.177.1 by mise (current), Hermes 0.23.5 by its
  own updater (newest not known), OpenCode 2.5.1 by mise (current), pi 1.9.0 by npm (1.10.0 out). The heart
  answered over the road that its Ymir is older than the door.
- In a real browser over DevTools: the real tables at 1440 (full page) and 390 (cards, nothing overflows);
  accessibility pass: 11 controls, none unnamed, none under 44 px, 55 text elements, none under AA. **An update
  pressed for real** on a fixture seat with a stand-in harness: *Update Proof Harness on fixturehost* →
  `1.0.0 -> 1.1.0` → the table read 1.1.0. No harness on this seat was updated.
- Found by the proof and fixed: the update answered before the seats were read again, so the table kept the old
  version; and a `grep -q` under `pipefail` made the door's test flaky.

## Not done

- No real harness was updated on this seat (that is the operator's to choose); the road commands were proved on a
  stand-in.
- The other seats answer only once their pinned Ymir carries this door.

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 5): written with the change.
