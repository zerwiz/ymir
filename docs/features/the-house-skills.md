# Skills in the House gate — list, inspect, edit, install, retire

## What it is

The Skills room of the House gate (`#/house/skills` in Hlidskjalf) shows every skill the house holds, on
every shelf, from the one skill index (`bin/agents/skill-index.sh`). You can read a skill, edit it, write a
new one, install a skill pack, and take a skill out of use.

## The shelves, and what you may change

| Shelf | Where | Here |
|---|---|---|
| `ships` | the repo (the pinned runtime) | read-only. A shipped skill changes by pull request |
| `local` | this checkout's `.agents/skills-local/` | edit; move aside |
| `home` | your home, `$YMIR_HOME/.agents/skills/` | edit, create, install a pack, retire, restore. Every change is shipped through `bin/vault/home-sync.sh` |
| `box` | this machine's box shelf | edit; move aside |
| `pi` | `~/.pi/agent/skills/` | edit; move aside (a link is unlinked, never followed) |

A link carries the rule of the place it points to: a pi-shelf link into your home is a home skill.
A file another user owns (a system shelf) is read-only. A skill inside a synced vendor pack is never edited
in place — the next sync would undo it — so fix it upstream.

## How to use it

- **Find a skill:** type words in *Find a skill by word*; the shelf chips narrow the list.
- **Read it:** choose it. The panel shows its `SKILL.md`, where it really lives, and its files.
- **Edit it:** change the text and press *Save the skill*. The index is written again at once. A skill with
  no `description:` is saved with a warning: the finder cannot find it.
- **Write a new skill:** *Install a skill* → a name (lower case and dashes) and what it does → *Create the
  skill*. It lands on your home shelf.
- **Install a pack:** *Install a skill* → its https git URL → *Install the pack*. It is the vendor road
  (`bin/agents/skill-vendor-sync.sh`): the pack keeps its upstream layout and is kept current by its sync.
- **Take a skill out of use:**
  - On the **home** shelf, *Retire this skill* writes its folder into the shelf's retire list
    (`$YMIR_HOME/.agents/skills/.retired`). It leaves the index, the store and every search; its files stay in
    your home. A skill inside a vendor pack retires the whole pack. *Restore* (under the list) takes it back.
  - On a **machine** shelf, *Move off this shelf* moves it into `~/.local/share/ymir/skills-removed/`. Nothing
    is deleted.
- **Check the index:** *Check the index* runs `skill-index.sh --check`; *Rewrite the index* writes it again.

## Why retire and not delete

The home's door carries writes and appends only and never deletes a tracked file (Rule 11, *retire by
moving*). So a home skill leaves use by one line in a list, which travels to the heart like any other write.

## The JSON routes

```
GET  /api/house/skills                  {index, shelves, skills[], retired[]}
GET  /api/house/skills/one?shelf=&path= {body, files, owner, editable, why, real, link, vendor}
POST /api/house/skills/check            skill-index.sh --check
POST /api/house/skills/reindex          write the index again
POST /api/house/skills/save             {shelf, path, body}
POST /api/house/skills/install          {url, name?, branch?} | {name, description, body?}
POST /api/house/skills/remove           {shelf, path}
POST /api/house/skills/restore          {folder}
```

A skill's `owner` is `ships`, `home`, `machine` or `readonly`; `editable` says whether this room may write it.

## From a terminal

```bash
bin/agents/skill-index.sh --shelves     # where each shelf is, and the index
bin/agents/skill-find.sh "<words>"      # find a skill
printf 'my-old-skill\n' >> "$YMIR_HOME/.agents/skills/.retired" && bin/agents/skill-index.sh   # retire by hand
```

## If it does not work

- *"a shipped skill changes by pull request"* — it is in the repo; change it on a branch.
- *"the pack did not sync"* — the URL could not be cloned; nothing is left on the shelf.
- *NOT shipped* after a save — the home's door did not take it (the heart is down, or a conflict); the
  change is on this seat and `bin/vault/home-sync.sh status` says what waits.

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 1): written with the room.
  Fix note: `docs/fixes/hlidskjalf/2026-12-11-the-house-gate-and-its-skills-room.md`.
