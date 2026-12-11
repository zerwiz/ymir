Read when: writing, moving or committing anything private (a plan, a memory, a note, an identity, a schedule), deciding where a file belongs, or keeping a home current.

# The home and private data

Part of the Ymir contract. The prior text is kept verbatim in `docs/contract-history/AGENTS-2026-11-24.md`.

## The first law (RULES/04)

**Never store personal or private data in this repo.** Not a secret, a key, a name, a plan, a schedule, a client, a
credential or a note-to-self. Not in a file, a comment, a commit message, a test fixture or a document. This repo is
public; the home is the vault.

**The repository is 100 % agnostic** (2026-11-14, RULES/04 and RULES/25). At the operator's word: *"it's critical that
ymir's repo is 100% agnostic; our special tooling etc belongs in ymir home"* · *"it's a public repo and users might run
their fleets in different ways."* The first law forbids private **data**; this widens it to private **shape**.

- **What belongs here:** only what any operator's install needs: the engine, the apps, the tools, the gates, the
  `*.example` templates, and the documents that teach them.
- **Never here, in any file:** a real person, client, company, mail domain, meeting or NDA; the operator's host names,
  user names, tailnet name or addresses.
- **Never assumed:** a machine count, a role layout (which machine is the heart), a delivery road (who merges), or a
  model on a particular box. All of these are read from the operator's home (`hodd/data/fleet.json`,
  `hodd/identity/projects.yaml`, `config/`), and the default is a fleet of one machine.
- **The operator's special tooling lives in the home.** Automations written for one company's meetings, one client's
  boards, one mail domain or one person's workflow go to `$YMIR_HOME/.agents/skills/` and the home's own scripts and
  config. A feature this repository ships is generic first.
- **Examples use invented names** (`Ada`, `example.org`, `host-a`). Fix notes name roles (*the heart*, *the dev
  machine*, *a second machine*), never a machine.
- **It is audited, not trusted.** A whole-tree scan for the operator's names, domains and hosts runs on the heart's
  clock twice a day and on every push, with the deny list kept in the home. A finding is a red gate and a notice to the
  operator (the operator's plan 287).

## Where the home is

Everything private lives at **`$YMIR_HOME`** (default `~/Documents/ymirhome`), env-driven, never in this repo.
`$YMIR_HOME/hodd/` **is** the private data path; there is no second, flat copy. `bin/vault/hoard-lib.sh` resolves it
(`hoard_root`), and it is the single source of truth: a script that needs the hoard calls it, never a hardcoded path.
All scripts reference `$YMIR_HOME` (with `YMIR_HOARD`, `YMIR_STATE_DIR` and the like as overrides). The repo ships
`*.example` templates; the runtime reads from `$YMIR_HOME`, never from the repo tree.

The home has **four shelves**, one kind of material each (plan 331, 2026-11-19):

| Shelf | Holds |
|---|---|
| `hodd/` | the **record**: memory, identity, plans, secrets, reference and docs |
| `life/` | the **operator's own material**: personal, work, marketing, meetings and outreach |
| `state/` | **runtime state** written by supervisors |
| `config/` | **settings** (for example `agents.yaml` and per-machine overlays) |

**Where each shelf lives is not restated here.** Read it from `$YMIR_HOME/.ymir-layout.yaml` (the shape) and
`$YMIR_HOME/hodd/identity/home.yaml` (the master register: every register and the shelf it governs). Prose that
describes the layout goes stale the first time a shelf moves. An older home is moved by migration
`0026-life-and-state-out-of-hodd`, which leaves the links `hodd/life -> ../life` and `hodd/state -> ../state` for one
release cycle. Eir's `hoard` surface names a shelf holding the wrong kind of material, and
`bin/gates/guards/retired-path-guard.sh` refuses a new file that teaches a retired path. The how-to is
`docs/features/the-four-shelves.md`.

Where outputs go, in the shelves' terms:

| Kind | Where |
|---|---|
| Business and strategy | `$YMIR_HOME/hodd/identity/companies/` |
| Marketing and social | `$YMIR_HOME/life/marketing/` |
| Software specs | `$YMIR_HOME/life/work/` |
| Personal and schedules | `$YMIR_HOME/life/personal/` |
| Daily logs | `$YMIR_HOME/hodd/memory/daily/YYYY-MM-DD.md` |
| The global audit (Runes) | `$YMIR_HOME/hodd/memory/runes_audit.md` |
| Shared **public** assets | `midgard/` (in this repo) |

**Plans** live only in the canonical ledger, one shelf per project:
`svartalfaheim/<realm>/projects/<project>/plans/` with its README as the index. The `memory/plans/` shelf is retired;
never file a plan there. `hodd/plans/` holds only live personal working plans. `BROKK_PLANS_DIR` may point the runtime
at the ledger. The private contract lives at `$YMIR_HOME/AGENTS.md` (untracked); its shape is `hodd/AGENTS.example.md`.

## Editing the home

- Edit the home through `bin/vault/home-sync.sh`: `begin` before the edit, `ship "<msg>" <named paths…>` straight after.
  It commits, pushes, and merges and retries on a lost race; it never forces (RULES/50). Allocate a plan number only
  after `begin`, and ship the file that claims it in the same minute.
- **Where the fleet registry says `"home_door": true`, the heart is the one writer** (plan 126). The same `begin` and
  `ship` send your files to the heart; a seat's clone is a backup and never commits. A refused write (`stale base`) is
  mended with `bin/vault/home-door.sh take <path>`, then edit and ship again. With the heart down, writes are queued.
- **Stage named files in the home; never `git add -A`.** A scratch file written seconds earlier (a plaintext backup, a
  decrypted copy) would be swept into a commit and pushed. This happened on 2026-09-17 and cost a history rewrite; the
  incident is recorded in `hodd/docs/secrets-vault.md`.
- **Realm boundaries are sacred** (law 5). Determine the active realm (tenant) first; load
  `svartalfaheim/<realm>/.env.realm` for realm secrets; scope every file operation to that realm's tree; never touch
  another realm without the Allfather's explicit approval. Private data is scoped per operator, and a clone must never
  inherit another's hoard.

## Documents show the latest; data logs append (RULES/06)

A **document** (a rule, a contract, a skill, a plan, a note in `$YMIR_HOME`) shows the current truth in its body: edit
it in place to the latest text, and never append an `Update <date>:` section that patches the text above it. Every
change is recorded at the end in its `## CHANGE LOG`: when, who (person or seat), what changed, why, and the source
(the request, PR or plan). Old wording lives only in that log and in git history. The change log itself only grows.

A **data log** is the system's memory and is **appended to, never rewritten, never truncated, never lost in a move**:
the Runes ledger (`$YMIR_HOME/hodd/memory/runes_audit.md`, chained by checksum), the decision log, the fix notes
(`docs/fixes/`, one file per fix), the well, event streams, trails, the wake queue and append-only tables. A
correction is a **new** entry citing the old one. A migration, re-clone or backup **must carry every data log** and
the whole private set; verify the set by name before and after any move. The contract is folded the same way, with
the prior text also kept verbatim in `docs/contract-history/` so `bin/seat/contract-coverage.sh` can prove no fact
was lost.

## For open-source release

The repo contains only public artifacts (source code, public docs, `*.example` scaffolds). All private data lives at
`$YMIR_HOME` and syncs between machines through the user's private GitHub repo. A fresh clone →
`bin/engine/ymir-install.sh` → choose `$YMIR_HOME` → optionally link a private GitHub repo → done.

## Keeping a home current

- **Structure updates:** `bin/engine/ymir-migrate.sh status|apply` runs versioned, idempotent migrations in
  `.agents/migrations/` (for example `0001-hodd-layout`). Install and Gróa call it.
- **Update (Gróa):** `bin/agents/groa-update.sh [--check]` fast-forwards the runtime and every registered home, never
  forced, then mends forward; `bin/agents/brokk-update.sh` is her alias, and the `groa-update` skill (`/updateymir`) is
  her door. She reports `reread-Brokk` and `galdr-reread`: when the instruction surface moved, re-read `AGENTS.md` and
  reflect it in the owning Galdr asset. Exit 4 means the update moved but surfaces are still owed;
  `config/owed-accepted.txt` in the home names the ones the operator accepts.
- **Repair (Eir):** `bin/agents/eir-doctor.sh [check|fix]` composes every `*-ensure.sh` surface, diagnoses the system and
  mends what is broken.
- **Your agent set:** `config/agents.yaml` (template `.example`, private; at `$YMIR_HOME/config/agents.yaml` after
  install) picks each agent's harness and model: `bin/fleet/agents-config.sh show|apply`, and
  `bin/agents/agent-run.sh <agent> "<task>"`. Pi runs both local and hosted
  models unless a figure's row names another harness (`models.md`).
- **Skills:** one galdr-style skill per figure (a `SKILL.md` router + `assets/`); same-figure split pairs are
  consolidated (`ymir · urdh · saga · nornir · nsr`). The registry is `.agents/skills/README.md`.

## CHANGE LOG

- **2026-11-25** — written when the contract was split by topic (plan 369 item 7); its text is folded from the
  sections of the prior `AGENTS.md`, kept verbatim in `docs/contract-history/AGENTS-2026-11-24.md`.
- **2026-12-06** — the counsellor seat, at the Allfather's word: the RULES/06 section now says a document is edited in
  place to the latest text with its history in its CHANGE LOG, and only data logs are append-only. Was: "appended to,
  never rewritten" for the rules and everything in `$YMIR_HOME`.
- **2026-12-10** — an Eindri (errand registry-and-law-true): *Your agent set* now says pi runs both roads. Was: "Local
  models go to **pi**, hosted ones to **opencode**". Prior text: `docs/contract-history/AGENTS-2026-12-10.md`.
- **2026-12-11** — an Eindri (errand heart-home-door): *Editing the home* says what changes when the home door is on
  (plan 126: the heart is the one data store).
