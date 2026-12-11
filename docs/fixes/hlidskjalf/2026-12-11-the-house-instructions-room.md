# The House gate's Instructions room: one editor over what every agent loads

**Component:** hlidskjalf · the House gate · bin/seat (the seat render)

## What was missing

Plan 259 §15.8: *"Custom instructions injected into every agent, edited in one place"* stood as **partly**.
The seat render (`bin/agents/seat-identity.sh --render`, linked by `bin/seat/seat-surface.sh`) put the seat's
header and the pinned core into every harness, but the operator had no place of his own in it: anything he
wanted every agent to know had to go into the public contract (by PR) or be pasted by hand into a harness
file the next render overwrote. No surface showed which file each harness actually reads.

## What changed

- **`bin/agents/seat-identity.sh` render:** after the core, both renders (`AGENTS.seat.md` and
  `CLAUDE.seat.md`) carry *The operator's own instructions* when `$YMIR_HOME/hodd/identity/instructions.md`
  (every seat) or `instructions.<host>.md` (this seat) has text. No file, no section. The header is
  unchanged, so `seat-surface.sh --check`'s laws still read where they did.
- **`bin/seat/seat-surface.sh --surfaces`** (new, read-only): every harness file, what it resolves to, and its
  state (`seat`, `other`, `absent`, `no-harness`).
- **The Instructions room** (`server/house/rooms/20-instructions.ts`, `src/gates/house/Instructions.tsx`):
  the harness table, the two files, the render and the core (read-only). A save writes the file, runs
  `seat-surface.sh` and `seat-surface.sh --check`; when either refuses, the old text is written back and
  rendered again (409). A good save is shipped through `bin/vault/home-sync.sh`.
- On a phone the harness table becomes one card per harness, each cell named.

## Proof

- `bash tests/test_seat_identity.sh`: 21 passed (6 new: both files in the render, Claude's after its import,
  after the core, the header unchanged, no file no section).
- `bun test server/house/` in `apps/hlidskjalf`: the room's 7 tests pass against the real render copied into a
  scratch repo with a scratch HOME and home — a save renders into the harnesses present and passes the check;
  a per-seat file; clearing both files takes the section out; a roster with no entry for the seat makes the
  render refuse and the old text comes back; a missing scope and a 70 KB body are refused.
- `npx tsc --noEmit`: clean. `tests/house-cloth.test.ts` judges the new tab with the rest.
- In a real browser over DevTools (gate API and Vite from this worktree on spare ports):
  - **Real data, read-only:** six harnesses on heimdall, all *reads this seat's render*; the seat answers as
    its sealed name; the render (11,640 bytes) and the pinned core shown. 1440×900 and 390×844 screenshots;
    at 390 the table is cards and nothing overflows. Accessibility pass (`tests/house-a11y-pass.js`): 10
    controls, none unnamed, none under 44 px, 49 text elements, none under AA. The only console error is
    `/api/stream` through the dev proxy, not this room.
  - **A save on a fixture home with its own bare remote and a scratch HOME:** typed an instruction, *Save and
    render into every harness* → the note *Saved and rendered … the check passed*; the scratch
    `AGENTS.seat.md` ends with the instruction under *For every seat*; `~/.claude/CLAUDE.md` and
    `~/.codex/AGENTS.md` linked to the renders; the fixture remote received `instructions: every seat (House gate)`.

## Not done

- No proof from a release on a second machine (the fleet roads are down).
- Another seat renders the shared file only on its own next render; the room does not reach other seats.

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 2): written with the change.
