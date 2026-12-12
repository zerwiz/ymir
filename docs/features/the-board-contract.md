# The board contract — how Ymir talks to a board without knowing its engine

> **Retired 2026-12-11** (Gimlé plan 359, at the Allfather's word). Plane left Gimlé and Ymir, and the board's jobs
> left with it: the contract's doors (`docs/reference/retired/boards/`, where they rest), the collaboration kit's board road, `collab.sh publish`, the
> board-engine ward and its test. The code is kept as a record in `docs/reference/retired/boards/`. The text below
> describes the feature as it was.

Ymir is public. The people who install it have GitHub, perhaps Trello or Jira, and usually no Gimlé. So Ymir
keeps one **board contract** and leaves each board engine to the place that owns it. This house's own board is
Plane, served by the Gimlé suite, and that code lives in the Gimlé repository.

## What it is

The contract is a small set of verbs over a card: `plans · cards · card · create · move · assign · comment ·
link · relate · cycle · sync-plan`. A card has a title, a state **group** (`backlog · unstarted · started · review ·
done · cancelled`), labels, links and a stable key. Ymir never uses one engine's state names.

Each project's row in the home's registry (`hodd/identity/projects.yaml`) names its board:

```yaml
board:
  adapter: mcp
  place: <the board's address for this project>
  mcp:
    url: https://…/mcp
    token_from: claude-mcp:<server> | env:<NAME> | vault:<NAME>   # a reference, never a value
```

The `mcp` adapter (`bin/boards/board_adapter_mcp.py`) reaches any board that speaks the contract over MCP.
Gimlé's MCP is one such board, and its `board_contract` tool names the tool that answers each verb.


**Relations (`relate`, added 2026-11-22).** A card can be related to another card by kind — `relates_to · blocking ·
blocked_by · duplicate · start_before · start_after · finish_before · finish_after` — and its relations read back by
kind. On the Gimlé engine the verb is the MCP tool `add_relation(place, card, relation, other)`, read with
`list_relations(place, card)`. A plan card shows its family three ways: its **parent** (the card's `parent`), its
**related plans** (relations), and its **documents** (links).

**Other tools (added 2026-11-22).** The registry row's `board.adapter` picks the adapter, and every one answers the same
verbs (`bin/boards/board_adapters.py`): `file` keeps a `BOARD.md` table in the project for a project with no online
tool, `github` uses GitHub Projects v2 through `gh`, and `trello` uses the seat's Trello grant. Where a tool has no typed
relations, they are kept as links: a Trello attachment, a GitHub comment, a `BOARD.md` column. Example rows are in
`plans/board.yaml.example` of the collaboration kit.

```yaml
board: {adapter: file, place: .}                                          # BOARD.md in the project
board: {adapter: github, place: owner/repo, github: {project: 1}}         # GitHub Projects v2
board: {adapter: trello, place: <trello board id>}                         # Trello
```

**The done date.** When a plan is closed by an appended `**Status:**` line, the card records the date that line was
appended: a comment `closed YYYY-MM-DD`, and the board's own completed field where it has one (Trello's complete due
date, a GitHub project `Done` date field, the `Done` column of `BOARD.md`). The date is read from the line itself, else
from `git blame`; with neither, none is written.

## What you need

- A `board:` block in the project's registry row.
- The token the block names, reachable on this seat. A `claude-mcp:` reference reads Claude's MCP config,
  including a `headersHelper`.

## The commands

```bash
bin/boards/plan-sync.sh --project ymir                      # the plan ledger onto the board
bin/collab/collab.sh publish <repo> --project ymir --dry-run # the baton's §3 and §4 as cards, written with --yes
bin/collab/collab.sh who                                     # the roll; the board column comes from board_roll:
```

For the roll, the operator's register (`hodd/data/collaboration.yaml`) names the command that answers for
the board on its `host:`:

```yaml
board_roll: python3 ~/gimle/src/gimle/systems/board/who-board.py
```

## Limits

- An engine's own features (Plane's pages, views, webhooks, workspace seeding) are not in Ymir. Use the
  board's own MCP for those.
- A project with no `board:` block is refused by name. Nothing is guessed.
- A register with no `board_roll:` shows the board column as `unread` and says why.

## The ward

`bin/gates/guards/board-engine-guard.sh` refuses a **new** file that names Plane's API, the old Gimlé folder under `bin`,
or a Gimlé host from the home's list (`config/gimle-hosts.txt`). It runs at commit and on every push.
A line that must stay can be waived with `board-engine-ok: <why>` on the same line.

## If it does not work

- `the token named by 'claude-mcp:<server>' is not there`: the seat's Claude config has no such MCP server,
  or its header helper printed nothing.
- `project '<id>' has no board: block`: add the block to the registry row.
- The fix note is `docs/fixes/records/2026-11-20-the-board-engine-leaves-for-gimle.md`.

## CHANGE LOG

- 2026-11-20 — first written: the board contract, the split, and the board-engine ward (plan 335).
- 2026-11-22 — the `relate` verb: typed relations between cards (Gimlé `add_relation`, `list_relations`).
- 2026-12-11 — retired with the board (Gimlé plan 359): `bin/boards/`, `board-engine-guard.sh` and its test, the kit's
  board road and `collab.sh publish` moved to `docs/reference/retired/`.
- 2026-12-12 — a worker (errand rework of PR #1082, at the judge's item): the retirement note names the doors where they now rest.
