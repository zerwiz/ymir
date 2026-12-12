# Fix: the canary moves into the plane, with its history; Ymir keeps the shim and the install

**Date:** 2026-12-12 · **Component:** canary · **Plan:** 392, 259 §15.16

## What was wrong

Plan 259 §15.16 (the Allfather, 2026-12-12) rules one Elixir plane: `zerwiz/ymir-plane`, an OTP umbrella with the
apps plane, rooms, arm, runner and canary. The canary was a second Elixir codebase in `systems/canary/`: two planes.

## What changed

- `systems/canary/` left Ymir **with its history** (`git filter-repo`, its three commits with their authors, dates and
  subjects) and is `apps/canary/` in `zerwiz/ymir-plane` (pull request zerwiz/ymir-plane#6). Four files changed on
  the way, each written in that repository's `docs/split/canary.moved.tsv`: the umbrella's build paths, the default
  root (now the pinned Ymir runtime, since the tree it lives in is not Ymir), and three home paths spelled with
  `Path.join` or `<home>/` (one of them in a doc comment).
- `bin/canary/canary.py` stays the shim: it finds the plane through `bin/apps/app-path.sh ymir-plane` (a developer's
  `YMIR_APP_YMIR_PLANE_DIR`, else the installed app) and runs `mix canary` in its `apps/canary`, exactly as before.
  `canary.py where` prints the folder. With no plane it refuses by name: `bin/apps/apps.sh install ymir-plane`.
- The app registry gains `ymir-plane` (`contract: 1`, `moved:` with `moved_also: systems/canary`, installed by
  default on the heart, forge and dev seats), so the removal is a move, not a deletion (`bin/no-delete-guard.sh`).
- `bin/fleet/fleet-ensure.sh raise_canary` installs the plane first where it is missing.
- `bin/apps/split-ledger.py` knows a folder outside `apps/`: a `DIRS` entry with a slash is a path from Ymir's root.
- `.agents/tests/canary.test.sh` tests the shim (no plane: refused and named; a dev checkout: found) and runs the
  canary's suite through it where the plane is installed.

## Proof

- `bin/apps/split-ledger.py verify canary --repo <ymir-plane> --app-ref eindri/plane-canary --ref origin/main
  --moved docs/split/canary.moved.tsv --after-removal`: files 14 (missing 0, declared changes 4), history 3 of 3,
  records 7 fix notes kept, ties 0 — **nothing lost**. State: the canary's records live in the state shelf, not in
  its folder; the move does not touch them.
- `bin/no-delete-guard.sh --staged`: 14 files left with their app — a move.
- `.agents/tests/canary.test.sh`: the shim's two checks pass; with `YMIR_APP_YMIR_PLANE_DIR` set to the plane's
  checkout, the canary's 15 tests pass through it.
- `python3 bin/apps/tests/test_split_ledger_paths.py`: 5 checks pass.
- On a dev seat, `mix canary probes` from the plane's `apps/canary`: the arm, the bridge, the doors and honcho all ok.

## Order

Merge after zerwiz/ymir-plane#6 lands on that repository's `main`: until then `bin/apps/apps.sh install ymir-plane`
finds no `install.sh` there, and a seat updated to this commit would have no canary.
