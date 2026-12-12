# Plan sync — a project's plans as whole cards on its board

> **Retired 2026-12-11** (Gimlé plan 359, at the Allfather's word). Plane left Gimlé and Ymir, and the board's jobs
> left with it: no plan becomes a card, and `plan.sh new`, `note.sh` and `home-sync.sh ship` no longer touch a board. A plan's
> number comes from the ledger, origin's copy of it, and the heart's claim. The code is kept as a record in `docs/reference/retired/boards/`. The text below
> describes the feature as it was.

## What it is

One command that mirrors a project's plan ledger onto that project's board, **one whole card per plan**. People and
agents can then read, sort and discuss plans where the rest of the work already lives.

The ledger stays the record. The card is a generated view of it, and says so on its first line:

| The card carries | How |
|---|---|
| title `NNN · <plan title>` and the label `plan` | from the ledger's index (or the file's first heading) |
| the plan's full text — headings, tables, lists, quotes, code | sent as Markdown, opened by `🔒 generated from the file — edit the file, not this card` |
| the plan's phases, each with its accept line | **sub-items** `NNN.<id> · <phase>`, each saying `Done means: …` |
| a link, *Plan file in the home* | from `board.file_url`, else the home's own git remote |
| the state | the state **group** from the ledger's status |
| a done date | `closed YYYY-MM-DD` when an appended status closes the plan |
| diagrams | the board draws each ```` ```mermaid ```` block where it can; one it cannot draw stays code and is named in the report; a label with a line break, bracket or colon is written quoted (`ID["…<br/>…"]`) first |

A phase is a row of any table in the plan that has a `#` column, a phase or step column, and an accept or *done means*
column.

## What you need

- A project row in `$YMIR_HOME/hodd/identity/projects.yaml` with a `board:` block (below).
- The project's plan ledger in the home (a README index is used when there is one; any `NNN-*.md` at the ledger's root is
  mirrored too).
- A board that speaks the board contract over MCP, and a token for it, **referenced** by name — never written down.

```yaml
board:
  adapter: mcp
  place: <the board's address for this project>
  mcp:
    url: https://<the board's MCP>/mcp
    token_from: claude-mcp:<server>      # or env:<NAME>, or vault:<NAME>, or a list of these tried in order
  plans: <home-relative ledger path>     # optional; default records.in_home.plans, then the realm layout
  file_url: https://<host>/<repo>/blob/main/{path}   # optional; default from the home's git remote
```

## The commands

```bash
bin/boards/plan-sync.sh --project <registry-id> --dry-run   # print what would be created or changed; write nothing
bin/boards/plan-sync.sh --project <registry-id>             # mirror the whole ledger
bin/boards/plan-sync.sh --project <registry-id> --plan 343  # only one plan (repeatable)
bin/boards/plan-sync.sh --file <path/to/NNN-plan.md>        # one plan; its project is found from the registry
bin/boards/plan-sync.sh --file <path> --road                # only say whether this seat can reach the board
bin/boards/plan-sync.sh --project <registry-id> --include-old   # also the reference archive old-plans/
```

A full run ends with the counts, then the count per place, then anything it could not do:

```
plan-sync acme/Demo: plans=294 created=3 upgraded=288 updated=0 unchanged=3 steps=412 failed=0
count acme/Demo: ledger=294 plans · board=294 plan cards
not synced: plan 77 (…): <why>
not drawn (kept as code): plan 338 diagram 2: <why>
```

## The plan tools keep the board current by themselves

You do not need to run the sync after editing a plan. These tools call `bin/boards/plan-card-after.sh` when they
finish, and it syncs that one plan's card in the background:

| Tool | When |
|---|---|
| `bin/records/plan.sh new` (and the `ymir_plan` MCP tool) | a plan is created |
| `bin/records/note.sh` (and the `ymir_note` MCP tool) | a section is appended to a plan |
| `bin/vault/home-sync.sh ship` (and `ymir_push`) | a plan file is shipped to the home's remote |

It always says what it did, by name — never a silent skip:

| You see | It means |
|---|---|
| `plan-card: plan 343 → <place>: syncing in the background (log: …)` | the card is being brought up to date |
| `plan-card: plan 343: no road to the board on this seat — …` | this seat has no token for the board; the reason follows |
| `plan-card: …: no project with a board: block keeps its plans where … lies` | the plan's project has no board |
| `plan-card: off on this seat (YMIR_PLAN_CARD=0)` | the hook was turned off on purpose |

The log is `~/.local/state/ymir/plan-sync.log` (set `YMIR_PLAN_CARD_LOG` to move it).

## How a status becomes a state

Plan-sync speaks the board contract's **state groups**, never one engine's state names. The `mcp` adapter turns a group
into the board's own state.

| Ledger status begins with | Group |
|---|---|
| `built`, `done`, `landed`, `shipped`, `complete`, `live`, `fixed`, `merged` | `done` |
| `superseded`, `retired`, `withdrawn`, `rejected`, `abandoned`, `cancelled` | `cancelled` |
| `partial`, `active`, `building`, `in progress`, `started` | `started` |
| `approved`, `ready`, `briefed` | `unstarted` |
| anything else (`opened`, `proposed`, no status) | `backlog` |

The status comes from the README index row when it has one, otherwise from the plan's own header. A new sub-item opens
in `unstarted`, or in `done`/`cancelled` when the whole plan is.

## Safe to run again

- **Idempotent.** Every card it writes ends with `[stamp: <group>.<hash>]`. One listing of the place shows every stamp,
  so an unchanged plan is recognised without reading its card, and a second run writes nothing.
- **Short cards are upgraded in place.** A card from the first, one-line pass is found by its number and title and
  rewritten whole. A second card is never made.
- **A move on the board stands.** If someone moves a card by hand, the next run leaves it there until the ledger's own
  status changes.
- **Only its own cards.** It touches cards that carry the `plan` label *and* the `NNN · ` title shape, and their own
  sub-items. It never deletes a card, and never edits one of yours.
- **A board that cannot list a place to its end stops the run.** The board must answer `offset` when listing; one that
  shows only a window would let a second pass create cards again. `--dry-run` still works.
- A board that answers *too many requests* is waited out and retried; writes are paced (`YMIR_BOARD_PACE`, seconds,
  default 2.5), because a board's own API may allow only about 60 calls a minute, shared by everyone on its key.

## What it does not do

Modules and pages are not needed: a card with sub-items carries a whole plan. A project whose board is another tool
(Trello, GitHub Projects) needs its adapter, which plan 335 names and this change does not ship. An unknown `adapter:`
is refused by name.

## If it does not work

| You see | It means |
|---|---|
| `has no board: block` | the project's registry row names no board |
| `no road to the board — the token named by '…' is not there` | no reference resolves on this seat (a `claude-mcp:` reference reads the harness's fixed header, or asks its `headersHelper`); the value is never printed |
| `HTTP 403` / a Cloudflare 1010 | the request lacked a User-Agent or the token is not allowed in that place |
| `cannot list a place to its end` | the board's door is older than the contract; bring it up to date |
| `no state in the group` | the board has no state for that group; add one on the board |
| `not drawn (kept as code)` | the board could not draw that diagram; it shows as code, and a browser with the live renderer still draws it |

## CHANGE LOG

- 2026-11-20 — opened with plan-sync (plan 335, phase 3): one card per plan, through the board contract and the `mcp` adapter.
- 2026-11-20 — whole cards (plan 335, 3b): the full text as Markdown, phases as sub-items, a link, diagrams drawn by the board, a stamp for idempotence; `--plan`, `--file`, `--road`; the plan tools sync a plan's card after every change.
- 2026-11-21 — a ledger in the project's own repository (`board.plans_repo`), index rows with no link, and a ledger's own status words and phase columns (`board.status_map`, `board.phase_heads`).

## 2026-11-21 — when the plans live in the project's own repository

Some projects keep their plan ledger inside their own code repository, not in the home. Plan-sync can now read that
ledger. Name it in the `board:` block:

```yaml
board:
  adapter: mcp
  place: <the board's address for this project>
  mcp: { url: https://<the board's MCP>/mcp, token_from: claude-mcp:<server> }
  plans_repo:
    clone: <path>          # absolute, or relative to your home folder; default the row's local_clone, then repo
    ref: origin/master     # the git ref that is read; default origin/<git.default_branch>
    dir: plans             # the ledger's folder in the repository; default plans
    fetch: true            # fetch the remote first; default false
  status_map:              # optional: this ledger's own status words
    record: done
  phase_heads:             # optional: this ledger's own phase-table column words
    id: [n, slice]
    name: [slice, task, work]
```

| Behaviour | Why |
|---|---|
| The ledger is read **at the ref**, never from the checkout | a clone that is behind, or on a branch, or holds a draft, cannot put a stale or unfinished plan on the board |
| `fetch: true` moves only remote-tracking refs | your checkout and your branches are never touched |
| The card says the file is *in the repository* and links to it | the link is built from the row's `git:` block (`host`, `owner`, `repo`, `default_branch`) unless `file_url` names one |
| An index row with no link is read | a README table with a `Status` column and rows like `\| 07 \| Title \| partial \| … \|` is matched to the one file starting `07-` |
| `status_map` is tried before the built-in words | a ledger that marks history as `record` can say that means `done` |
| `phase_heads` adds column words, it never removes the built-in ones | a ledger that calls its phases *slices* and numbers them `N` gets its sub-items; other ledgers read exactly as before |

`--file` finds a repository ledger too: a file inside the clone's ledger folder belongs to that project.

| You see | It means |
|---|---|
| `no git clone at …` | `plans_repo.clone` (or the row's `local_clone`) is not a git checkout on this seat |
| `cannot read plans/ at <ref>` | the ref does not exist in that clone; check `ref`, or set `fetch: true` |

The board door can also answer "no such place" for a place it lists in the same answer, or "no such state" for a state
the place has already listed, when its own lookup is rate-limited. The adapter now waits and asks again in those cases,
as it does for a 429. A state the place truly lacks is still refused by name.

## Every plan tool feeds the board, on its owner, with no number taken twice (2026-11-22)

| What | How |
|---|---|
| **One road for a new plan** | `ymir_plan` in pi, `ymir_plan` in the MCP and `bin/records/plan.sh new` are the same road: the plan file, its header with `Status: open`, the index row, and its card on the board |
| **No number taken twice** | the next number is after the highest in the ledger **and** the highest on the project's board (`plan-sync.sh --project <id> --highest`). The board is the one place every machine writes at once, so two machines that have not pulled each other's commits still take different numbers. A machine with no road to the board uses the ledger alone (`YMIR_PLAN_BOARD_CHECK=0` turns the board check off) |
| **On its owner** | a new plan card is assigned to the row's `board.assignee` (a name, an email, or a list), else to the operator in `hodd/identity/operator.yaml`. With neither, the card is unassigned; no one is invented |
| **Closed by appending** | a plan is append-only, so it is closed by appending a line `**Status:** done …` (or any status word). The last such line after the header wins, and the card moves to that state on the next sync |
| **An appended section moves the card** | `ymir_note` brings the plan's card up to date after the append, as `bin/records/note.sh` does |
| **From any harness** | the MCP door `ymir_board_sync` (project, plan, file, dry_run, highest) runs the sync |

## What a plan card carries besides its text

- **Start date**: the plan's `Opened` date, else the date of its first commit. Filled only when empty.
- **Owner**: the operator (or `board.assignee`). Filled only when the card has no assignee.
- **Labels**: `Labels: a, b` in the header; else words from the title and first section matched against `config/board-topics.yaml` in your home (copy `config/board-topics.yaml.example`). Labels are added, never removed.
- **Priority**: `Priority: urgent|high|medium|low|none`; a later line wins. A `priorities:` section in `board-topics.yaml` can give a topic a default. Filled only while the card's priority is none.
- **Parent**: `Parent: plan N` in the header. One parent, only when declared.
- **Relations**: `Stands on` plans relate (`relates_to`), `supersedes` / `renumbered from` mark a `duplicate`, `Blocked by: plan N` marks `blocked_by`. Documents under `docs/` or `hodd/docs/` are attached as links.

Run `plan-sync.sh --project <name> --dry-run` to list every change before it is made.
- 2026-12-11 — retired with the board (Gimlé plan 359): the board doors moved to `docs/reference/retired/boards/`, the MCP
  door `ymir_board_sync` left, and the plan tools no longer call `plan-card-after.sh`.
