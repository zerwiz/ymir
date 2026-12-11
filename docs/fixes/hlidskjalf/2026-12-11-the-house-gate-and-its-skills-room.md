# The House gate, and its first room: Skills

**Component:** hlidskjalf · the House gate (new) · bin/agents (the skill index)

## What was missing

Plan 259 §15.8 measured what Cloudroom offers that the house lacks. *"Skills: list, inspect, edit, install,
remove from the app"* stood as **partly**: the shelves and `bin/agents/skill-find.sh` existed, but no surface
showed them, and Hlidskjalf's `/api/skills` read one shelf of five (`.agents/skills`) and nothing could be
changed. §15.9 track C asks for a view and actions over what exists, never a second index, each with a JSON
route Bilskirnir and Landviði read.

## What changed

- **The House gate** (`#/house`, new): `src/gates/House.tsx`. Its tabs are files under `src/gates/house/`
  found by `import.meta.glob`; its server rooms are files under `server/house/rooms/` found by reading the
  directory (`server/house/index.ts`). Adding a room adds two files and edits no list, so the six rooms that
  follow on their own branches never collide. `GET /api/house` lists every room and its routes (the contract).
  `server/index.ts` gains one route line; `realms.ts`, `types.ts`, `metadata.ts`, `Shell.tsx` gain the gate.
- **A gate may carry a room in its hash** (`#/house/skills`): `gateFromHash` and `setGate` in `state/store.ts`
  read the first segment, so a deep link to a tab is not rewritten to the bare gate.
- **The Skills room** (`server/house/rooms/10-skills.ts`, `src/gates/house/Skills.tsx`): every skill on every
  shelf from the generated index; one skill's `SKILL.md`, its files, where it really lives and who owns it;
  save, create, install a pack, retire/move, restore, check and rewrite the index. Every action answers only
  this machine's own window (loopback, same origin, JSON). A shipped skill is refused (it changes by PR); a
  skill inside a synced vendor pack is refused (the next sync would undo it). Home changes are shipped through
  `bin/vault/home-sync.sh` with named paths.
- **`bin/agents/skill-index.sh --shelves`** (new): the shelf roots and the index path from the one resolver, so
  the gate never resolves a shelf itself. The answer is remembered for five minutes per root and home.
- **The retire list** (new): a shelf may carry `.retired`, one skill folder (or pack) per line.
  `skill-index.sh` (index, store, `--check`) and `skill-find.sh`'s live walk leave a retired skill out; its
  files stay. `--check` calls the index stale when a retire list is newer than it.

## Why retire, and the bug the proof found

The first build removed a home skill by moving its folder and shipping the old folder's parent. The browser
proof against a fixture home showed `home-sync.sh` staging a tracked folder with `git add -f`, so the
**ignored** `skills.yaml` was committed with the move. Reading further: on a seat in door mode (heimdall),
`ship` goes through the home door, which carries writes and appends only and refuses a deleted tracked file
(Rule 11, *retire by moving*). A move cannot travel that road at all. So a home skill now leaves use by one
line in `.retired` — a plain write the door carries — and Restore takes the line out. A machine-shelf skill
(nothing tracked) is still moved aside into `~/.local/share/ymir/skills-removed/`, and a link is unlinked,
never followed.

## Proof

- `bun test server/house/ tests/house-cloth.test.ts` in `apps/hlidskjalf`: 18 pass (the room against a scratch
  repo, HOME and home with the real resolver copied in; the cloth test over every House file).
- `bash .agents/tests/skill-index.test.sh`: all passed, five new checks (shelves; retire, stale, honoured,
  green, restored).
- `npx tsc --noEmit` in `apps/hlidskjalf`: clean.
- In a real browser over DevTools (Playwright, gate API and Vite from this worktree on spare ports):
  - **Real data, read-only:** 237 skills over five shelves (ships 38, local 0, home 176, box 10, pi 13);
    owners home 176, ships 38, machine 20, readonly 3. Screenshots at 1440×900 and 390×844; at 390 nothing
    overflows the viewport. The accessibility pass (`tests/house-a11y-pass.js`): 250 controls, none unnamed,
    none under 44 px, 734 text elements, none under AA. No page exception; the console's only errors were
    other gates' routes during a gate restart and a browser network change.
  - **Actions, on a fixture home with its own bare git remote and a scratch HOME** (the operator's home was
    never written): edit and save → commit `skills: edit .agents/skills/demo-skill/SKILL.md (House gate)`
    pushed by `home-sync.sh`; create → `skills: add proof-craft to the home shelf`; retire → a commit of
    `.agents/skills/.retired` alone, the files still on disk; restore → the line removed and the skill back in
    the index.
- The pass found and fixed: a 30 s client timeout under a load average of 70 (now 60 s and a cached shelf
  answer; the list answers in 13 ms warm), `.dim` text at 3.24:1 and the error red at 4.45:1 (now `muted`
  and bone text on a danger edge).

## Not done

- No proof yet from a release on a second machine (the fleet roads to the other seats are down).
- Installing a pack was exercised for its refusals only; a real pack install clones from the network and
  ships a large tree, and was not run against the operator's home.
- The design steward's review is asked for in the PR.

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 1): written with the change.
