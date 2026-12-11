## seat · unversioned · 2026-12-11 — pi's root names the release, and a flip re-points it

### Why

`ymir doctor` read `one-home pi FAIL`: pi's root settings or `.ymir-root` named the working tree. Two code paths let
that happen. `runtime-root.sh` had no `~/ymir-runtime` default (the arm's resolver had one), so a run whose home named
no pin recorded the checkout. And a repoint wrote the release folder the pin resolved to that day, so the next flip left
the config naming an old release. `pi-extensions.test.sh` was also red: one document named a retired path, and the
worktree section judged the machine it ran on (door seated, door first on PATH) instead of the worktree road.

The first cure written here wrote **the pin's own path** into the root configs, so a flip carried them along. That was
wrong, and it is the same fault in a new coat: pi de-duplicates on `path.resolve`, which follows no symlink, while its
cwd is `process.cwd()` — physical. So a root naming `~/ymir-runtime` and a pi started in the pin (whose cwd is the
release) are TWO homes to pi: both trees load, every tool registers twice, and pi refuses every extension it would have
loaded. `valknut-load.sh --check` compares textually and the one-home door compared physically, so nothing saw it.

### What changed

- `runtime-root.sh` falls back to a seated `~/ymir-runtime`, and writes the **release** the pin resolves to today —
  one canonical spelling, never a symlinked route to the same tree.
- `runtime-roots.py` judges a value by its SPELLING, not only by which checkout it lands in: a path that resolves into
  the runtime but is spelled another way (the pin, a link beside it) is a fault, named by `scan` and re-pointed by
  `repoint`. One backup per file is kept, however often this runs.
- `release.sh flip` re-points the root configs onto the release it lands on (`repoint_roots`), so the root still
  follows the pin without carrying the pin's spelling.
- `pi-door.sh` compares the settings entry as `path.resolve` spells it against the cwd's tree as `process.cwd()`
  spells it, and drops a duplicate spelling (discovery off, the cwd's own pins named once) instead of handing it
  through. Two spellings of one directory are two homes to pi, whatever they are to us.
- `pi-extensions.test.sh` gives its worktree section a scratch seat, prints the failing rows, and can run from an
  errand worktree (it judges the extension tree HEAD carries).
- The retired path is no longer named in the harness-integration asset.

A seat already pointing at its checkout, or at the pin, is moved by one command: `bin/seat/runtime-root.sh repoint`.

### Proof

`bash .agents/tests/pi-extensions.test.sh` passes (25 checks, `# pi-extensions: all checks pass`), and
`bash bin/seat/tests/test_pi_door.sh` passes 8 of 8.

The pin case is the ward's own: `bin/seat/tests/test_roots_load_the_runtime.sh` case 8 builds a pin that links to
`current`, writes a root config the way the judged version did, and proves (a) `scan` refuses the pin's spelling and
names the release, (b) `repoint` writes the release into the settings and `.ymir-root`, (c) a pi started IN THE PIN has
one load path by pi's own rule, (d) the door hands that session through, (e) a `release.sh flip` re-points the configs
onto the release it lands on and keeps ONE backup.

## CHANGE LOG

- **2026-12-11** — written with the change.
- **2026-12-11** — an Eindri (errand council-fix-shim-pi-council), reworking PR #1044's item 2: the pin's own path is
  no longer written into any root config. pi de-duplicates on `path.resolve` (no symlink) while its cwd is physical,
  so the pin's spelling is a second home; the release is written instead, and `release.sh flip` re-points the configs.
  `runtime-roots.py` judges the spelling, the door compares as pi compares, and the ward gained the pin-link case.
