# The inventory reads each text once

**Date:** 2026-12-12 · **Component:** gates · **Found by:** plan 409 §5 (the lean house): the "review writers", two
`python3 - <tree> write` processes the box watch saw at about 320 MB and a full core each

## What broke

The process was `bin/gates/inventory.sh`, the generator of `bin/INDEX.md` and the backend register, in write mode.
The weave (`bin/records/weave.sh`), the install, the update and the session start run it, once per worktree they
touch, so on a busy heart two or three ran at once. On this tree one run took **73 s of a full core and 340 MB**:

- **Every door re-read every other door.** To count who names a door, it read all 1,705 tracked `bin/` files from disk
  again for each of the 1,689 doors: 2.8 million reads, 52 s of the 73.
- **One string four bytes wide.** The corpus (every tracked text, 43 M characters) was joined into one string. One
  non-ASCII character anywhere makes Python store the whole string at four bytes a character: 172 MB, beside a 79 MB
  list of the same texts.

## The fix

Each text is read once and reduced to what the verdicts ask of it:

- the **door names it contains**. A door's name is made only of `[\w.-]`, so every occurrence of it lies inside one
  maximal run of those characters. Each distinct run is looked up once against the set of door names, which gives the
  same answer as `name in text` for every name, without keeping the text;
- the **`import`/`from` phrases**, for the import test of a Python door with no caller.

A name outside the door names (none today) is answered by reading the texts again, never guessed.

| | Before | After |
|---|---|---|
| write, this tree | 73 s, 340 MB | 9 s, 124 MB |
| `--check`, this tree | 72 s, 332 MB | 10 s, 129 MB |

Every generated page is byte-for-byte what the old scan wrote; only the inventory's own line count moved.

## Test

`bin/gates/tests/test_inventory_lean.sh` (gate `inventory-lean`): on a fixture with a name inside a longer name, a path,
non-ASCII text and an import phrase, every door's callers match a plain substring scan, and the tested and no-caller
verdicts hold; on this tree, `--check` stays inside 45 s and 200 MB. The old code passes the first half and fails the
budget (72 s, 332 MB).

The numbers: `docs/performance/inventory.md`.
