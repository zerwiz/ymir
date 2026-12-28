# Brokk Distro Runtime — the definitive runtime spec

> Purpose: the maintainer's reference for how Ymir turns any verified harness into **Brokk** — home layout, the short Sága digest head and its on-demand sections, Gleipnir, Sýn/Gná supervision, the Nornir cron spine, the Einherjar/Erindi/Vör worker model, restart semantics, and the production acceptance criteria.

Companion docs: `norse-naming.md` (the component law and map), `porting-upstream-to-norse.md` (how this runtime was ported from the validated upstream distro), `docs/plans/29-brokk-distro-runtime.md` (the plan).

## 1. What the Brokk distro is

A **distro** is not a model, harness, CLI, or app. It is a **directory of instructions, skills, tooling, policies, and state conventions that turns a general-purpose agent into a specialized one**. Launching a supported harness inside the clone *instantiates the primary agent and makes the user the operator*.

The upstream distro this was ported from states the mechanism at `README.md:36-41` of `$BROKK_UPSTREAM`:

> "Brokk is an agent distro for running a crew of agents. An agent distro is a portable directory of instructions, skills, tooling, policies, and state conventions that turns a general-purpose agent into a specialized one. There is no app to install: the cloned repo is the distro — `AGENTS.md`, bundled Brokk skills, and helper scripts that any terminal coding agent can follow. Launching a supported harness inside it instantiates your first mate — and makes you the Allfather."

Ymir adopts the identical shape, retargeted:

| Upstream role | Ymir role |
|---|---|
| Primary agent (first mate) | **Brokk** |
| Human operator (Allfather) | **Allfather** |
| Sub-agents (Eindri) | **Eindri** |
| Crew spawn (fm-spawn) | **Einherjar** (`bin/agents/einherjar-spawn.sh`) |
| Agent-execution road (`fm-spawn`/`fm-send`/`fm-watch`/`fm-teardown`) | **the engine** (`src/ymir_runtime/`) — four verbs, python, stdlib only; the doors are thin adapters over it and the old road keeps running until parity is proven (plan 58, Phase 1) |
| Worktree engine (Yggdrasil) | **Yggdrasil** (`<BROKK_HOME>/.yggdrasil/<id>`) |
| Isolated home variable (`FM_HOME`) | **`BROKK_HOME`** |

**Brokk = the primary.** Read-only over projects except under a concrete, approved operation. **Eindri = sub-agents.** One autonomous agent per task, isolated worktree, optional Utgard sandbox. **Allfather = the operator.** Talks only to Brokk; Eindri never address the Allfather.

## 2. Home layout — tracked vs private

`BROKK_HOME` selects an *instance's private* `data/`, `state/`, and `config/`, while scripts continue to come from the tracked code root (`BROKK_ROOT_OVERRIDE`, defaulting to the repo root). This is the upstream `FM_HOME` separation (`$BROKK_UPSTREAM/AGENTS.md:42-54`) mapped onto Ymir.

```text
BROKK_HOME = repo root ($YMIR_ROOT)  ── platform home
           = svartalfaheim/<realm>/         ── realm home (when provisioned)

tracked (shared, committed)            private (gitignored)
  AGENTS.md                              data/     durable context + briefs
  opencode.json                          state/    runtime records, lock, status
  bin/            runtime scripts        config/   local operating choices
  .agents/        skills, profiles       .yggdrasil/  ephemeral task worktrees
  .pi/ .opencode/ .claude/ .codex/ .cursor/   harness adapters
  docs/           plans, masterplan
```

Resolution order used by every script (all overridable):

| Variable | Default | Meaning |
|---|---|---|
| `BROKK_ROOT_OVERRIDE` | `dirname(bin)/..` | the tracked code root; scripts are read from here |
| `BROKK_HOME` | `BROKK_ROOT_OVERRIDE` | the private home that owns `data/ state/ config/` |
| `BROKK_DATA_OVERRIDE` | `$BROKK_HOME/data` | durable context + per-task briefs/reports |
| `BROKK_STATE_OVERRIDE` | `hoard_state_dir` (`$YMIR_STATE_DIR` → `$YMIR_HOME/state`) | lock, cron, metas, status logs, backups |
| `BROKK_CONFIG_OVERRIDE` | `$BROKK_HOME/config` | cron.yaml, eindri-harness, dispatch rules |

### Shared operator state

Sága and `scripts/start.sh` check the checkout and the configured pin before taking locks
or launching services. Gróa, pin refresh, deployment and release activation check the same
destination. A build must never move a state directory into the release or delete one when
another copy exists. The guard checks the resolved directory and the filesystem identity.
A conflicting path stops the operation. Read-only checks never create a link.

Runes can be written before the first session. Unless `BROKK_RUNES_LOCK` is explicit,
the ledger lock lives directly under `YMIR_STATE_DIR` or the chosen home's `state`.
The code checkout and per-worker state overrides cannot split that lock.

### 2.1 Tracked surface

| Path | Holds |
|---|---|
| `AGENTS.md` | The always-loaded contract: mandate, naming, laws, routing |
| `opencode.json` | `default_agent: "brokk"`, the `brokk` primary, subagent profiles, `skills.paths: [".agents/skills"]` |
| `bin/` | Every runtime script (Sága, Sýn, Gná, Gleipnir, Nornir, Einherjar, Erindi, Vör, Rödd, Runes, Hamr) — and the engine's own doors (`bin/engine/ymir-engine.sh`, `bin/records/ymir-state.sh`) |
| `src/ymir_runtime/` | **THE ENGINE** — `seat · status · send · stop` behind one interface, with `worktree · harness · backend · container · heartbeat` below it, and the state crafts under `state/` (`lock` · `runes` · `envelope` · `queue`). A harness never reads it; only a `bin/` door calls it |
| `src/ymir_runtime/state/` | **THE STATE** (plan 58's `state/` shape) — `lock.py` (Gleipnir) · `runes.py` · `envelope.py` · `queue.py`, with `bin/records/ymir-state.sh` as their door. `bin/vault/gleipnir-lock-lib.sh`, `bin/records/runes-append.sh`, and the wake-queue primitives in `bin/time/brokk-wake-lib.sh` are THIN SHIMS over them; parity is the proof |
| `tests/` | Unit tests BESIDE the modules (`src/ymir_runtime/tests/`, reached by a bare `python3 -m unittest` from the root) and the e2e proofs (`tests/e2e/engine-proof.sh`) |
| `.agents/` | Skills (`skills/`), Eindri profiles (`subagents/`), sandbox (`sandbox/Dockerfile.utgard`), tools, bus |
| `.pi/extensions/` | `syn-turnend-guard.ts` (Sýn), `gna-pi-watch.ts` (Gná), `lib/vordr-sessionstart-supervisor.mjs` (Vörðr), `lib/rodd-operational-input.ts` (Rödd) |
| `.opencode/plugins/` | `saga-sessionstart.js`, `syn-watch-arm.js`, `syn-turnend-guard.js`, `syn-pretool-check.js`, `syn-cd-check.js`, `lib/rodd-operational-input.js` |
| `.claude/settings.json` | `SessionStart` + `Stop` hooks (run-tier) |
| `.codex/hooks.json` | `SessionStart`, `PreToolUse`, `Stop` hooks (nudge-tier; payload via stdin) |
| `.cursor/hooks.json` | `sessionStart`, `stop`, `preToolUse` hooks (interactive only) |
| `docs/plans/`, `docs/masterplan.md` | Plans and the append-only order ledger |

### 2.2 Private surface (`.gitignore` at repo root)

`data/*` (except `*.example`), `state/*` (except `.gitkeep`), `config/*` (except `*.example`), `.yggdrasil/`, `svartalfaheim/*/.env.realm`, `.env.local`.

| Path | Holds | Notes |
|---|---|---|
| `data/operator.md` | Allfather preferences/working style | read at every session start; inspect-then-update |
| `data/projects.md` | realm-scoped project registry | one row per project |
| `data/learnings.md` | curated, dated, evidence-backed facts | prune often |
| `data/realm.md` | active realm name | `way-of` today |
| `data/backlog.md` | pointer to `docs/masterplan.md` open orders | never replaces the masterplan |
| `data/<id>/brief.md` | the Erindi brief handed to an Eindri | fixed `Delivery contract: mode=<mode>` line |
| `data/<id>/report.md` | a scout Eindri's deliverable | report only, no branch/PR |
| `state/.lock` | Gleipnir session lock (bare pid) | written by `bin/vault/gleipnir-lock-lib.sh`, the shim over `src/ymir_runtime/state/lock.py` |
| `state/<id>.meta` | task metadata (harness, model, worktree, backend…) | authoritative task record |
| `state/<id>.status` | append-only best-effort event log | last line = last event, not current state |
| `state/<id>.inbox/` | Brokk→Eindri steering message files | `mv NNN.msg handled/` is the ack |
| `state/cron.pid`, `state/cron.log` | Nornir scheduler loop + log | managed by `bin/time/nornir-cron-start.sh` |
| `state/.cron-fired/`, `state/.cron-locks/` | once-a-day date guards + per-job flock | chronological edge protection |
| `state/.wake-queue` | durable Sága wakes | drained, stay until acknowledged; the TSV `<epoch>\t<seq>\t<kind>\t<key>\t<payload>` line is written by `src/ymir_runtime/state/queue.py` through the `bin/time/brokk-wake-lib.sh` shim |
| `state/.supervision-armed`, `state/.watch.heartbeat` | Sýn arm marker + liveness | guard is inert until the first arm; the arm is a SERVICE (plan 58 Phase 2) and keeps both written whether or not a session is seated |
| `state/.arm.lease`, `state/.arm.event`, `state/.arm.wake` | the arm's lease, its delivery slot, its append-only journal | `pid=<pid> starttime=<st> gen=<n> mode=<systemd\|daemon> session=<pid\|none> heartbeat=<epoch> state=<dir>`; `bin/pi/syn-watch.sh status` and Eir's `arm` surface read the lease, `bin/pi/syn-watch-arm.sh` carries the event out |
| `state/.lock-path` | resolved session-lock path | pointer the harness extensions read; written by `gleipnir_lock_acquire`. The lock is machine-local but the pointer lives in the synced home, so a pointer outside the current user's home is stale: both harness readers validate it and heal it (2026-09-23) |
| `state/backups/` | Muninn memory snapshots | written before any prune |
| `state/observer.log`, `state/observer.last` | Huginn observation output | read-only bridge |
| `workspace/memory/runes_audit.md` | Runes chained JSONL ledger | append-only, never rewritten |

## 3. The Sága session-start digest — a short head, and sections on demand

**Appended 2026-11-14 (plan 275, item 28) — the digest was built backwards.** It pre-loaded
nineteen sections: 55–57 KB, **696 lines**, about 14,000 tokens, of which 156 were errands
finished days ago — and three SessionStart hooks re-injected it at every compaction. A digest
nobody can afford to read is not a digest.

So `bin/time/saga-session-start.sh` now prints **a head of ≤ 60 lines and ≤ 8 KiB**, and
everything else is a **section asked for by name**. It still composes existing scripts and
re-implements none of them.

**Appended 2026-11-14 (plan 293 part 3) — the head says what never landed.** The audit of 36
agent panes found 22 worker branches pushed and clean, four merged, and nothing anywhere in the
session start saying the rest were still waiting — while one machine's local `main` held 19
commits that existed on no remote at all. So the digest gained a **LANDING** section
(`SEC_LANDING`, backed by `bin/time/saga-land-warnings.sh`): a branch pushed with no pull request
is named with its age, and a local branch holding commits on no remote is named before it can be
lost. It is read-only, time-bounded, and offline is a clean sentence rather than a hang. In the
head it appears where it is now part of the shape — between `FLEET` and `CONTEXT DIGEST` — as a
compact count line that points at `--section landing` for every row; the well keeps at most two
lines in the head, so the head stays inside the 60-line / 8 KiB budget (measured 56 lines, 7,657 bytes with the 2026-12-28 caps in force).

| Mode | What it does | Side effects |
|---|---|---|
| *(no argument)* | the session start: the stages, then the head | lock, bridges, the well, and — for the helm only — the hall sweep, the handoff and cron |
| `--head` | the head alone | **none** (this is the compaction path; the lock is only read) |
| `--page` | the head, for a page that DRAWS it (Hlidskjalf's Runtime page) | **none at all** — a page load is not a hand on the helm: it takes no lock, writes no lease, and names the real holder from the arm lease |
| `--section <name>` | one section | the section's own (a read, except `bootstrap`, which re-probes idempotently) |
| `--list` | the twenty section names, one line each | none |
| `--check` | measures the head; **exit 1 over budget** | none |
| `--full` | a human wants the whole truth: head + every section | the stages |

The head is, in order: **the fixed core** (below), **the helm** (the lock, the lease line and
the Gná arm holder), **what needs the Allfather** (wakes, decisions, questions, his open todos
as counts), **the live errands**, and **the next step** — then one line naming the sections.
A `state/.seal-hold` that is in force is named there too, with its reason, owner and expiry;
an expired hold says so and no longer stops a merge (one reader: `bin/forge/seal-hold-lib.sh`;
listed by `bin/agents/pr-seal.sh hold`).

The decisions block calls `bin/agents/decision.sh head 3`: at most three open decisions across the
fleet, ranked by blocks a worker, security, money, then age, each with its recommendation and
default-on date. Plan 447: one daily Telegram digest (`bin/time/nornir-job-decision-digest.sh`)
carries the top five with buttons; the rest wait in the ledger without waking anyone.

### 3.0 The fixed core, and what is news

`bin/time/saga-head-core.md` is **one file** and the only copy: `~/ymir` is public and delivers
by PR; `$YMIR_HOME` is private and is edited only through `bin/vault/home-sync.sh begin` /
`ship`; apps run from the pin `~/ymir-runtime` → `releases/<sha>`; herdr and the stamped send
door (`bin/agents/eindri-send.sh`, `[from …]`); the Gná arm (one session holds it —
`bin/voice/rodd-arm.sh who`, and a session that does not hold it spawns, merges and drains
nothing); the finding tools (`skill-find.sh`, `where.sh`, `catalog.sh`, `fixes.sh list`); the
desk guard (`bin/desk/in-call.sh holder`); and the laws (named staging, no AI attribution, no
feature removed, DevTools in the real window on both machines, one fix note per change, commit
on `eindri/<errand>` and let the helm gather the PR). The head prints it; the seat law
(`bin/seat/herdr-run.sh`) and the spawn road (`bin/agents/einherjar-spawn.sh`) append the same
file, so a brief and a digest cannot disagree.

`bin/time/saga-head-lib.sh` is the policy for the errand block, and it reads with shell
builtins plus one `find -newer` (a process per seat record made the head cost 3.5 s):

| Record | Shown |
|---|---|
| claims life (non-terminal) | **always**, with its pane and age |
| terminal, newer than the last head | **once**, then folded into `state/.saga-head-seen` |
| terminal, older than the last head | never — the old digest already reported it |
| an UNKNOWN row whose pane cannot be read here (a tmux window on a machine without tmux) | **once**, as `reaped:`, then gone |
| a wake already presented whose errand has since closed | dropped from the queue by `bin/time/saga-wake-drain.sh` |

### 3.1 The stages (a session start only, and mostly the helm's)

| # | Stage | What it emits | Source / helper |
|---|---|---|---|
| 1 | **lock** | taken, or `READ-ONLY: the session lock is held by pid N` | `bin/vault/gleipnir-lock-lib.sh` → machine-global `brokk.lock` for the primary, per-home lock for an Eindri-home |
| 2 | **bootstrap** | tool floors, the model bridge, the well, the realm env | `bin/bridge/bifrost-bridge.sh --start`, `bin/bridge/mimir-bridge.sh --start` (both idempotent) |
| 3 | **handoff** | undelivered reports/questions swept into the wake queue (`--section wake`) | `bin/agents/eindri-handoff.sh sweep` |
| 4 | **hall sweep** | finished seats closed, a late boot adopted | `bin/seat/seat-reap.sh --sweep`, `bin/seat/seat-adopt.sh --all` |
| 5 | **cron** | the Nornir scheduler raised if it is down | `bin/time/nornir-cron-start.sh` |
| 6 | **skill index** | refreshed, never printed | `bin/agents/skill-index.sh` |

**Stages 3–5 are the HELM's.** A seat takes its own lock, so “the lock is held” alone does not
make a session the primary: a worker's session start sweeps nothing, writes no queue and starts
no scheduler (the seat law).

### 3.2 The sections

`lock · bootstrap · wake · seats · supervision · todos · agents · update · fleet · context ·
clock · today · recall · skills · models · assets · tools · cron · liveness · next` — each one
answers by name (`--section <name>`), and an unknown name is refused with exit 2, never a silent
empty. `liveness` is the expensive one (it judges every seat record through herdr); `context` is
the long read (the operator contract, the project registry, the learnings, the HOOD map).

**Appended 2026-10-26 (plan 136), kept as the record — `recall`.** The digest opens the well
before the work: `bin/records/mimir-recall-today.sh` derives the day's topic (a stated
`$STATE/.session-topic` first, else the newest bullet in today's daily log, else the newest open
forge order), asks the well scoped to the last 14 days, and prints the truth that goes with it —
*recall is memory, not authority*. A missing topic is reported, never guessed, and the section is
capped at twelve lines so a slow or cold well cannot stall the session start. It is a section
now, not the head: the head points at it, the agent drinks when the work needs it.

### 3.3 The runner — source routing

`bin/time/saga-sessionstart-run.sh` decides, from the session-open source, whether the open is a
session start or a reminder. It exits 0 on every ordinary transport path: a failed session start
must reach the agent as digest text it can act on, never as a refusal to open the session.

| Source | Behavior |
|---|---|
| `startup`, `new`, unknown | run `bin/time/saga-session-start.sh` (stages + head); touch `<house state>/.session-start-complete` |
| `clear`, `compact` (and `resume`, `reload`, `fork`, once the mark exists) | `CONTEXT RE-EMIT (source=…)` then **`--head` only** — the stages already ran, and a compaction is the same session asking to be reminded |
| `--pi-prerequisite` and `BROKK_SESSIONSTART_INELIGIBLE=1` | intentional stand-down, exit 3 |

The mark lives on the **house's shelf** (`$YMIR_HOME/state/.session-start-complete`), never in
the tree, which a packaged install replaces. The source is passed with `--source` or parsed
from a Claude/Codex-shaped JSON hook payload on stdin. Before routing, the runner raises the
Mimir well bridge so `:4602` listens on **every** open.

### 3.4 Harness adapter matrix

| Harness | Surface | Mechanism | Tier |
|---|---|---|---|
| OpenCode | `.agents/harness/opencode/plugins/saga-sessionstart.js` | `session.created` → run `bin/time/saga-sessionstart-run.sh` once per session id, inject via `client.session.promptAsync`; `syn-watch-arm.js` owns `session.idle` | nudge/run |
| Pi | `.pi/extensions/syn-turnend-guard.ts` | native session-open run; digest injected before the first turn; re-emit on compaction; refuse blind turn end | run |
| Claude Code | `.claude/settings.json` (project) and `~/.claude/hooks/saga-session.sh` (user scope, seated by `bin/seat/harness-extensions-install.sh`) | `SessionStart` runs the runner; the user-scope hook **resolves the current home** (the project, then the pin, then the source) so one entry serves every checkout — the three per-home entries it replaced injected three digests; `Stop` runs the guard and the async arm | run |
| Codex | `.codex/hooks.json` | `SessionStart` pipes the payload to `saga-sessionstart-run.sh`; `Stop` runs the guard; `PreToolUse` runs the Sýn seatbelts | nudge |
| Cursor | `.cursor/hooks.json` | `sessionStart` captures digest and returns `{additional_context}`; `stop` returns `{followup_message}` on guard exit 2; `preToolUse` runs seatbelts | interactive only |
| Grok / Kimi | not yet ported (see `.claude/settings.json` guards `${GROK_AGENT}`/`${GROK_HOOK_EVENT}` to avoid double-fire) | — | — |
| Cursor | `.cursor/hooks.json` | `sessionStart` captures digest and returns `{additional_context}`; `stop` returns `{followup_message}` on guard exit 2; `preToolUse` runs seatbelts | interactive only |
| Grok / Kimi | not yet ported (see `.claude/settings.json` guards `${GROK_AGENT}`/`${GROK_HOOK_EVENT}` to avoid double-fire) | — | — |

`bin/fleet/hamr-harness.sh` (Hamr) detects the harness this process tree wears, in two layers: verified environment markers first (`CURSOR_AGENT=1`, `CURSOR_INVOKED_AS=cursor-agent`, `CLAUDECODE=1`, `PI_CODING_AGENT=true`, `GROK_AGENT=1`), then an 8-hop process-ancestry walk. It prints `claude|codex|opencode|pi|pi-signed|grok|kimi|cursor|unknown`. Subcommands: `eindri`, `eindri-model`, `eindri-effort` resolve the configured Eindri harness/model/effort from `config/eindri-harness` (format `<harness> [<model>] [<effort>]`; `default`/absent resolves to own).

Dispatch is **fail-closed**: `bin/agents/einherjar-spawn.sh` refuses any harness outside the verified set `opencode pi pi-signed` unless a raw launch command (a `--harness` value containing whitespace) is supplied as the deliberate escape hatch.

*Appended 2026-11-11 (plan 239 P5):* the verified set is now `claude opencode pi pi-signed`, in both `src/ymir_runtime/harness.py` (`VERIFIED`) and the spawner. A Claude seat is launched with `.agents/harnesses/claude-worker.settings.json`; when the engine declines an errand, `eindri-start.sh` refuses a harness the ordinary road cannot seat instead of swapping it for pi.

## 4. Gleipnir — the per-home session lock

Gleipnir is the impossible chain that binds one live Brokk session per home so a second session cannot mutate shared state.

- **File:** `state/.lock` (a bare PID) for an Eindri-home, machine-global `brokk.lock` for the primary — the pointer `state/.lock-path` is read by the Pi extensions.
- **Library:** `bin/vault/gleipnir-lock-lib.sh` (source-safe) is a **thin shim** over `src/ymir_runtime/state/lock.py` through `bin/records/ymir-state.sh`; the shell keeps its names (`gleipnir_lock_acquire`, `gleipnir_lock_release`, `gleipnir_lock_owner`, `gleipnir_lock_owned`, `gleipnir_pid_alive`, `gleipnir_lock_path`, `gleipnir_state_dir`, `gleipnir_root`) and the Python module owns the correctness. Verified by parity: the lock cycle through the shim is byte-identical to the shell it replaced, and the live readers resolve the same path, owner, and starttime.
- **Critical invariant:** the lock must bind to the **live harness process**, not the short-lived digest helper. Harnesses pass `BROKK_SESSION_PID`; when it is absent, `gleipnir_session_pid` walks the ancestry (up to 8 levels) for the harness itself (`pi`, `opencode`, `claude`, `cursor`, `codex`, `grok`, `kimi`, `muse`, `hermes`) and binds to that — only a run with no harness ancestor falls back to `$$`.
- **Why the walk matters:** running `bin/time/saga-session-start.sh` **manually** leaves `BROKK_SESSION_PID` unset. Writing `$$` recorded the digest helper's pid, which is dead a second later — an orphan lock that reads as "no live session" and silently blocks supervision from arming. The ancestry walk is the fix; a helper's pid is never authoritative.
- `gleipnir_lock_owned` walks up to 8 ancestry levels so a helper can prove the session owns the lock.
- **Refused lock ⇒ read-only session.** No spawn, steer, merge, drain, or repair. The digest says so in stage 1.
- **One lock per machine (primary).** The primary's lock is machine-global — `${XDG_STATE_HOME:-$HOME/.local/state}/ymir/brokk.lock` (override `BROKK_MACHINE_STATE_DIR`) — so a second checkout of the same host is read-only and cannot masquerade as its own home. **Eindri-homes are exempt:** an Eindri-home holds its own `<home>/state/.lock` so workers run in parallel with the primary (and on remote hosts). `data/eindri-home` or `BROKK_HOME_KIND=eindri` marks a home as an Eindri-home. `gleipnir_lock_acquire` writes `state/.lock-path` (the resolved path) for the non-bash harness readers, and the extensions fall back to the legacy `state/.lock` for a session that started before this contract. **The pointer's state dir is the operator's hoard state** (`gleipnir_state_dir` resolves through `bin/vault/hoard-lib.sh` for the primary, `<home>/state` for an Eindri-home), so writer and readers agree; a synced pointer naming another user's home (a box reinstalled under a new username) is rejected and healed rather than trusted.
- **Reclaim:** a lock whose pid is not alive is reclaimable; a live foreign pid is never overridden. The guard's `lockOwnership()` treats missing / other / pid 1 as non-owned.

## 5. Sýn / Gná — supervision model

Supervision is **event-driven and zero-token**: no polling by the model, no babysitting. It has three pieces.

| Piece | Figure | Owns | Files |
|---|---|---|---|
| The arm (the watch loop) | **Sýn** | one standing arm per home: polls the state dir, raises `signal:`/`stale:`/`check:`/`heartbeat:` when the primary is needed, and IDLES (never retires) when no session is seated | `bin/pi/syn-watch.sh` (thin door; `run` is the loop), `src/ymir_runtime/watch.py` (the behaviour), `tools/mill/systemd/ymir-syn-watch.service` |
| The thin client | **Sýn** | enters a vacant helm, seats/attaches to the arm, relays the raised line, exits | `bin/pi/syn-watch-arm.sh` |
| Turn-boundary guard | **Sýn** | refuses a blind turn end when supervision is off | `bin/gates/guards/syn-turnend-guard.sh`, `.pi/extensions/syn-turnend-guard.ts`, `.opencode/plugins/syn-turnend-guard.js` |
| Continuity messenger | **Gná** | arms, re-arms, delivers actionable wakes to the Pi session | `.pi/extensions/gna-pi-watch.ts` |
| Digest child warden | **Vörðr** | supervises the Sága digest child so Pi can stream and cap its output | `.pi/extensions/lib/vordr-sessionstart-supervisor.mjs` |

Mechanics:

- **The arm is a SERVICE (plan 58, Phase 2 — 2026-09-27), and its BEHAVIOUR is the ENGINE's (plan 58, Phase 5 — 2026-09-27).** The loop is `bin/pi/syn-watch.sh run`, seated once per home by `ymir-syn-watch.service` (`systemd --user`, `Restart=always` + `StartLimitIntervalSec=60`/`StartLimitBurst=10`, `WantedBy=ymir.target`; materialized by `bin/fleet/fleet-ensure.sh`, program `syn-watch`, roles heart+dev) or, where the one unit does not serve a state (a seat's private state, a probe), by a detached daemon. The lease, the heartbeat, the `up`/`idle`/`stale`/`down` verdict, the raise grammar, and the wake-queue flood brake live in `src/ymir_runtime/watch.py`; `bin/pi/syn-watch.sh` is only the interpreter and the argv, and defines nothing that could drift (it `exec`s `bin/engine/ymir-engine.sh watch`). `bin/pi/syn-watch-arm.sh` is the arm's **thin client**: it runs `gleipnir_lock_acquire` on a vacant helm, attaches to the arm for this home, writes nothing itself, and exits on a `signal:`/`stale:`/`check:`/`heartbeat:` line. The arm writes `state/.supervision-armed`, touches `state/.watch.heartbeat` and its lease every cycle, and **keeps standing when the session's lock owner dies** — a session-owned arm that dies with its session is exactly the fault this replaced (it flapped through 2026-09-27 and needed three hand re-arms). `bin/pi/syn-watch.sh status` reports `up` · `idle` · `stale` · `down` and exits non-zero on a gap; Eir's `arm` surface composes it; `BROKK_WATCH_INLINE=1` keeps the loop in the client for a probe, and an explicit `BROKK_STATE_OVERRIDE` gets its own detached daemon rather than commandeering the machine's unit.
- `bin/gates/guards/syn-turnend-guard.sh` is **inert until the first successful arm** (it returns 0 unless `state/.supervision-armed` exists). When armed, if the heartbeat is missing or older than `BROKK_WATCH_HEARTBEAT_STALE_SECONDS` (default 60), it prints the recovery instruction and exits 2 so the adapter re-prompts.
- **Do not arm before the first successful arm** and **never run `bin/pi/syn-watch-arm.sh` by hand** — the Pi/OpenCode extensions own continuity (arming THIS client, whose watch stands on its own). The PreToolUse seatbelts exist so the extension can deny a bash command that violates an invariant: `bin/gates/checks/syn-arm-pretool-check.sh` blocks backgrounding/detaching the arm (a real `&` or nohup/setsid/disown; `&&` chaining and `bash -n` are allowed), and `bin/gates/checks/syn-guard-pretool-check.sh` blocks destructive shapes against the session lock, the supervision markers, the append-only Runes ledger, the guard/extension machinery itself, secrets, and the fleet-steering registries. They are best-effort guardrails, not a security boundary.
- **Proofs:** `tests/e2e/arm-service-proof.sh [proof|systemd]` (the plan's gate, live: idle with no session, kill → returns, heartbeat fresh, `status` non-zero on an induced gap, Eir names it) and `.agents/tests/syn-watch-arm-silent-exit.test.sh` (the flood brake + the client relay).
- **Calm presentation** and the **Pi supervision branch** were deliberately dropped from the port; they are deferred (see `porting-upstream-to-norse.md` §6).

## 6. Nornir — the cron spine

Nornir are the fates who govern time. `bin/time/nornir-cron-start.sh` keeps exactly **one** lightweight scheduler loop alive (idempotent), started by the Sága session-start stage 5 (the helm's own start; a seat leaves it to the helm).

- **Schedule:** `config/cron.yaml`, one `HH:MM <command>` per line, `#` comments, with an optional **role gate**: `@heart[,role] HH:MM <cmd>` or `HH:MM @heart <cmd>`. Both orders parse (the 2026-09-24 fault: only the after-time shape matched, so every role-first line silently never ran). The scheduler runs only the jobs this machine's roles own, resolved from `bin/fleet/topology.sh` / `$YMIR_HOME/hodd/data/fleet.json` — record jobs ride the heart, model/bench jobs ride the forge, a dev body runs only its session jobs.
- **PID/log:** `state/cron.pid`, `state/cron.log` (rotates at `BROKK_CRON_LOG_MAX_BYTES`, default 1 MiB).
- **Once-a-day guard:** `state/.cron-fired/<key>` stores the date; the loop matches `HH:MM` once per day so a job cannot double-run in the same minute or across a loop restart.
- **No overlap:** each job runs under a per-job `flock` in `state/.cron-locks/`; a busy job is skipped with `cron skip (busy)`.
- **Environment:** every job inherits `BROKK_HOME`, `BROKK_STATE_OVERRIDE`, `BROKK_CONFIG_OVERRIDE`, `BROKK_ROOT_OVERRIDE`, `BROKK_REALM`; jobs run from `BROKK_HOME`.
- **Identity guard:** a live loop is a live pid whose `/proc/<pid>/cmdline` still contains `cron run:`, defeating pid reuse.
- **CLI:** `bin/time/nornir-cron-start.sh [--status|--stop]`; status prints `cron: running pid=N jobs=M` or `cron: stopped jobs=M`.

Current schedule (`config/cron.yaml`):

| Time | Command | Figure | Output |
|---|---|---|---|
| 07:00 | `bin/time/nornir-job-daily-briefing.sh` | Sága | `svartalfaheim/<realm>/workspace/memory/daily/YYYY-MM-DD.md` (deterministic, atomic re-run) |
| 06:00 | `bin/time/nornir-job-observer.sh` | Huginn | read-only, self-contained observation of the Ymir runtime; Runes + `state/observer.log`; `ABSENT` is never silence |
| 00:30 | `bin/time/nornir-job-memory-housekeeping.sh` | Muninn | snapshot memory trees to `state/backups/` **before** any prune; engine state reported, not faked |
| 00:00 | `bin/time/nornir-job-git-sync.sh` | Yggdrasil | `fetch` (safe, `--ff-only`) by default or opt-in `push`; never force, never discard unlanded work |

All jobs are **stateless spawns**: fresh process → inject directives → execute → write output → exit. Each carves a Runes line.

### 6.1 The role gate — one fact, every surface (plan 51)

A machine's **role** is ONE fact, declared once, and read by every surface that
would otherwise install, boot, schedule, or route wrongly. It is captured at
install time, before the step chain runs, by `bin/fleet/role-lib.sh` `establish_roles`:

```
role_resolution[4]{source,when}:
  "--role <r> | $YMIR_ROLE","the operator names it for this run; an unknown name is refused (exit 2)"
  "the fleet registry","$YMIR_HOME/hodd/data/fleet.json, read by hostname (bin/fleet/role.sh)"
  "the machine card","the host's own row in hodd/data/machines.md"
  "ask -> the safe body","asked interactively; a run that cannot ask takes `dev` (owns no record) and says so"
```

The components each role owes — the ONE table the installer gates on, and the
record the install folds into `hodd/data/machines.md`:

```
role_components[4]{role,components}:
  "heart","core · record · well · web · mesh"
  "forge","core · rail · harness · sandbox"
  "dev","core · harness · rail · desktop · web · mesh · well · sandbox"
  "hand","core"
```

Three surfaces derive from it, and no surface re-decides it:

- **install** — `bin/engine/ymir-install.sh` `role_gate`s each role-owned step; a
  component this machine's roles do not own is a `SKIP` naming the owning role.
- **boot** — `bin/engine/ymir-autoboot.sh` holds the ONE role→program table, shared with
  `bin/fleet/fleet-ensure.sh`.
- **cron** — `config/cron.yaml` lines carry `@<role>[,<role>]`; a dev body runs no
  `@heart` job.

The role is a *list* — a machine may hold two (`heart,forge` on a combined server,
`heart,dev` on an always-on box that is also a work machine); each surface unions
what its roles owe. A host with no declared role is never silently given every
part.

## 7. Einherjar / Erindi / Vör — the worker model

| Step | Figure | Script | Artifact |
|---|---|---|---|
| Write the errand | **Erindi** | `bin/agents/erindi-brief.sh <id> <repo> --mode <…>` | `data/<id>/brief.md` |
| Gather + launch the worker | **Einherjar** | `bin/agents/einherjar-spawn.sh <id> <project> --mode <…>` | Yggdrasil worktree + backend pane + `state/<id>.meta` |
| Read the worker's true state | **Vör** | `bin/records/vor-crew-state.sh <id>` | one line: `state: <…> · source: <backend|status-log|none> · <detail>` |
| Judge the PR (automatic) | **Forseti** | `bin/agents/eindri-review-spawn.sh <id>` | a scout-kind `<id>-review` errand + the verdict shelf |

**Delivery contract.** A ship brief carries a fixed machine-readable line `Delivery contract: mode=<mode>`; `bin/agents/einherjar-spawn.sh` refuses to launch a ship task whose explicit `--mode` disagrees, so an adjusted brief and the recorded task cannot drift. A scout brief carries `Delivery contract: mode=scout` and delivers `data/<id>/report.md` (no branch, no push, no PR).

**Modes** (ship): `direct-PR` (push `eindri/<id>`, open PR; never merge), `local-only` (work on `eindri/<id>`; Brokk merges local `main` after approval), `no-mistakes` (run the `no-mistakes` pipeline, open the PR it produces). Merge authority stays with the **Glitnir human gate** — Brokk never force-merges, and **a worker never merges its own PR**.

**The seat's own PR is sealed by the seat (2026-11-05, RULES/08 appended; plan 190).** A PR left open is a branch drifting from a moving `main`, so the seat's own green, conflict-free PR — its ONLY open one, `state/.seal-hold` absent — is merged by the seat's agent (the smith on its own machine, the helm in the main hall) through `bin/agents/pr-seal.sh seal <n>`, with one Runes entry naming PR, head and merge commit. `bin/agents/pr-seal.sh watch` raises ONE wake line through the arm (`state/.wake-queue`) naming PR, head, checks and the exact merge command; the sweep walks that road every time. Another hand's PR is never sealed, and no merge happens on red or on a conflict, under any flag.

**Isolation.** Every worker runs in a Yggdrasil worktree at `<BROKK_HOME>/.yggdrasil/<id>`, created read-only-referencing the project. herdr is the ORDINARY road — no container. Utgard is the EXCEPTION, chosen for untrusted code or an outsized task, never because an image is present. The brief DECLARES it (`Isolation: herdr|utgard — <why>`); `--isolation auto` honours the declaration, and a declared utgard with no image is a LOUD refusal, never a silent downgrade (2026-09-24). A sealed worker mounts the worktree at `/sandbox/workspace`, plus `state/` and `data/` at their host paths. The brief's first instruction to the worker is to verify isolation with `pwd -P` and `git rev-parse --show-toplevel` before touching anything.

**Status protocol.** A worker appends one line `{state}: {one short line}` to `state/<id>.status`; states are `working, needs-decision, blocked, paused, done, failed` (`paused` is configurable via `BROKK_PAUSED_VERB`). Each append wakes Brokk, so reports are sparse. `Vör` reconciles the possibly-stale log against the authoritative backend endpoint recorded in the meta and never infers current state from `tail -1` alone.

**Report-shelf handoff (2026-09-27).** The status line alone is not enough: the failsafe `bin/agents/eindri-handoff.sh sweep` reads only `$STATE/eindri-reports/<id>.md` and `$STATE/eindri-questions/`, never `state/<id>.status`. A worker's terminal act therefore writes its status line **and** a short report to `$STATE/eindri-reports/<id>.md` (what shipped, the PR, the proof); `bin/agents/erindi-brief.sh` carries that line in its template so every errand inherits it. The sweep runs at a helm session start (Sága stage 3) and on a Nornir cadence, idempotently. The fourth failure mode, written from life: **the worker wrote the wrong shelf.**

**The review spine — the judge sent after every ship (2026-09-27).** The delivery-gate law makes a PR the only way work leaves; the spine makes the PR audited before the Allfather's seal. A ship errand's terminal `done` (the terminal act `bin/agents/eindri-acclaim.sh <id> --terminal done --line "…"`) calls `bin/agents/eindri-review-spawn.sh <id>`, which reads the PR from the task's own record (`state/<id>.status` carries `done: opened PR <url>`) and seats **Forseti** as a scout-kind review errand through the einherjar road: `--scout --backend herdr --harness pi --model opencode-go/deepseek-v4.1-flash --effort high`. The fierce brief is filled from `.agents/assets/templates/review-brief.template.md` for THIS task (PR, branch, task id), and the verdict lands on the wake road at `state/eindri-reports/<id>-review.md`.

**One per task.** A `.reviewed` marker (`state/.reviewed/<id>`) is written only after the judge is SEATED, so a re-done never re-reviews, and a failed spawn leaves no marker so a retry can still seat the judge. `YMIR_AUTO_REVIEW=off` is the loud override (it prints why and skips); a failed spawn is queued as a loud wake, never silence. A scout opens no PR, so the spine never reviews a review. The judge is read-only by charter — Forseti's card keeps `edit: deny`/`write: deny`.

**The judge's verdict is the seal (2026-11-21, RULES/08 appended twice).** Every PR in the house's repositories is judged, and an APPROVE on green merges at once. Three doors carry it:

- `bin/forge/review-watch.sh --keeper` (the default on the heart; `YMIR_REVIEW_KEEPER=1` elsewhere) watches every repository in the registry's `git:` blocks. An open, non-draft PR with no judged record for its current head gets the judge, ONE at a time, through the spine (`eindri-review-spawn.sh --pr <url> --project <that repo's clone>`), in a herdr pane. While a judge is in flight, or where the judge's harness CLI is absent (the heart has no claude), the review is handed to a developer seat by `arm-send.sh` AND a turn typed into that holder's pane. Each pass first runs `judge-merge.sh sweep`.
- The spine writes `state/.reviewed/<review-id>.judged` (repo, pr, head) BEFORE the judge starts. The brief names that head; the judge writes `judged-head: <sha>`. A report older than the record, or naming another head, is never read as approval. The judge's harness and model come from the home's `forseti` row; for a claude-harness row the Claude name is used as written and a `YMIR_FORSETI_MODEL` provider/model pin yields (`bin/model/agent-model.sh` says so as a finding).
- `bin/forge/judge-merge.sh act <review-id>` (run by the review errand's terminal `done`, and by every sweep) reads `verdict[1]{result,count,list,seal}`. APPROVE calls `pr-seal.sh seal <n> --repo <r> --head <sha>`, which re-checks at that instant: registry repo, `gh api user` is the repo owner, head equals the approved head, every check SUCCESS and none pending, mergeable, no draft, no `hold` label, no `state/.seal-hold`. It merges with the `merge-method.sh` flag, a written body, `--match-head-commit`, and one Rune. Red: one comment naming the failing row, settled for that head. Pending or held: one comment, unsettled, retried each pass. NEEDS-REWORK: one comment with the items, and the opener's arm holder (the PR's `Arm:` line, else this seat) is told by the arm wire and its pane to start a coder errand on the PR's branch; the new head is judged again.

The how-to is `docs/features/the-judge-merges.md`; the fences are `bin/forge/tests/test_judge_merge.sh`.

**Steering inbox.** Brokk steers a live worker through durable messages in `state/<id>.inbox/NNN.msg`; the worker reads them in numeric order and acknowledges by `mv`-ing each into `state/<id>.inbox/handled/`. The move **is** the acknowledgement.

**Backends.** `tmux` (verified reference) or `herdr` (Þjazi protocol 14+). `config/backend` / `BROKK_BACKEND` / `TMUX` / `HERDR_ENV=1` select it. Spawn prints one line: `spawned <id> harness=<h> kind=<ship|scout> [mode=<m> yolo=<y>] backend=<b> target=<t> worktree=<wt> isolation=<on|off>`.

**Dispatch profiles.** `config/eindri-dispatch.json` holds natural-language rules choosing a per-task harness/model/effort. A profile is ACTIVE only when it parses, carries no unfilled `<...>` model tokens, and every rule's model is servable on THIS machine (`bin/fleet/dispatch-profile.sh active|validate`); the `$YMIR_HOME/hodd/config/eindri-dispatch.json` override wins when present. Install derives a real profile from the machine. When a profile is ACTIVE, `bin/agents/einherjar-spawn.sh` requires an explicit `--harness`/`--model` resolved from those rules (consultation backstop, so profiles are never silently skipped); with no active profile the spawn resolves harness/model FROM THE MACHINE (explicit flags → `bin/model/model-resolve.sh` → `config/agents.yaml` → the fleet law: local → pi, hosted → opencode, provenance printed and recorded) and never from a repo template. Verified harnesses: `opencode pi pi-signed`; effort values are `low|medium|high|xhigh|max`.

### 7.1 The engine — the road itself, with one interface (2026-09-27)

The worker model above is the *contract*. The **engine** (`src/ymir_runtime/`) is
what now carries it out, so the road stops being 156 shell scripts trying to be a
runtime:

```
verbs[4]{verb,returns}
  "seat(errand)","seat_id — worktree + harness + backend + record + heartbeat, all hidden"
  "status(seat_id)","working | blocked | done | idle, read from the record the system already writes"
  "send(seat_id, text)","a durable numbered inbox message FIRST, the pane steer second"
  "stop(seat_id)","reap the backend target, PROVE it is gone, record the terminal line"
modules[6]{file,owns}
  "worktree.py","Yggdrasil: create-or-reuse `.yggdrasil/<id>`; a squatter is a loud refusal, never an overwrite"
  "harness.py","Hamr: harness + model + effort with provenance, and the exact launch line"
  "backend.py","herdr first, tmux the verified fallback: launch · steer · liveness · kill"
  "container.py","the Utgard decision; herdr is owned, the sandbox is REFUSED (see below)"
  "heartbeat.py","the same judgement `bin/agents/eindri-heartbeat.sh` makes: silent | fresh | terminal | absent"
  "seat · status · send · stop","the four verbs, and nothing else public"
```

**The record is the old record.** `seat()` writes the SAME `state/<id>.meta` keys,
the same `working: launched … (heartbeat baseline)` line, the same `.launch.sh`, and
the same seat-private `BROKK_MACHINE_STATE_DIR`, so `bin/agents/eindri-heartbeat.sh`, Vör,
and Hlidskjalf's Fleet read an engine seat with no change at all. What it will not
do is *duplicate* a rule: the worth-a-smith verdict is asked of
`bin/seat/herdr-run.sh`, the door that owns the heuristic.

**Strangler, reversible.** `bin/agents/eindri-start.sh` and `bin/agents/einherjar-spawn.sh` call
the engine when it can fully own the errand and otherwise run the road they already
had. The hinge is exit **4** from `bin/engine/ymir-engine.sh` — "the engine will NOT own
this" — and a non-4 failure is fatal without falling back, because a half-seat is
worse than none. `YMIR_ENGINE=off` disables the handoff everywhere.

**What the engine does NOT own yet** (named, not implied): the Utgard sandbox
(declared utgard → exit 4, the old road keeps it), `--relaunch`, `fm-teardown`'s
backlog transitions and its secondmate-home retirement, and reading a worker's
reply (`send` delivers; `bin/agents/eindri-control.sh` reads). The gods
(`fm-spawn`/`fm-teardown`/`fm-watch`) still stand in the vendored runtime; their
decomposition is Phase 5, one god per PR. The supervision *library* twins are
collapsed — see 7.2 — and the watcher's behaviour and the landed-work gate are
now the engine's — see 7.4.

**Its own home.** `bin/engine/ymir-engine-ensure.sh` builds the engine's private venv
(`$HOME/.fleet/ymir-engine-venv`) at first use when `src/pyproject.toml` declares
dependencies. Since Phase 7 it declares `jsonschema` + `PyYAML` for the config
layer, so the venv is built and both `bin/engine/ymir-engine.sh` and
`bin/gates/checks/ymir-config-check.sh` prefer it; nothing is ever committed (the venv's
`*.egg-info/` is ignored). `bin/engine/ymir-engine.sh` sets `YMIR_ENGINE_ROOT`
so the engine knows the CODE tree it came from — which is not always what
`BROKK_HOME` points at (a caller may point the home at a project so its worktrees
land there).

### 7.2 One library, two names — the port twins collapsed (plan 58, Phase 5)

The port was **duplicated, not adapted**: `bin/agents/brokk-classify-lib.sh` 1770 =
`.agents/backend/fm-classify-lib.sh` 1770, and three siblings, drifting apart by
hand (classify 262 diff-lines, wake 384, lease 110, wake-grant 24). The collapse
keeps the **native side as the one implementation** and turns the vendored name
into a thin adapter — the plan's own "`brokk-*` and `fm-*` become thin adapters,
or one alias table" shape:

```
one_library[5]{native,adapter,why_native_wins}
  "bin/agents/brokk-classify-lib.sh",".agents/backend/fm-classify-lib.sh","the native verbs are Allfather-named and the vendored default crew-state door was missing"
  "bin/time/brokk-wake-lib.sh",".agents/backend/fm-wake-lib.sh","the native stall markers are eindri-home-named and it calls bin/fleet/hamr-harness.sh"
  "bin/agents/brokk-lease-lib.sh",".agents/backend/fm-lease-lib.sh","the native lib carries the resolved state/.lock-path read (Phase 0)"
  "bin/agents/brokk-timeout-lib.sh",".agents/backend/fm-timeout-lib.sh","the native file is the one that actually exists; the vendored classify sourced a missing bin/agents/brokk-timeout-lib.sh"
  "bin/time/brokk-wake-grant.sh",".agents/backend/fm-wake-grant.sh","the native door writes brokk-branch-eligible-owner-v1, the marker the Pi branch extension reads"
```

Each adapter maps the upstream `FM_*` env dialect onto the native `BROKK_*` names
(the upstream caller's own word is final) and sources the one library. The
upstream verb names were repointed onto the native ones in the vendored callers
in the same change, so an adapter defines **no behaviour**; a body added to one is
the second implementation the collapse exists to end. The `bin/`
doors (`bifrost`... `brokk-lease.sh`, `brokk-wake-grant.sh`, `skuld-branch-outcome.sh`,
the Pi extension's two calls) are unchanged, so the extension ABI is intact, and
the live vendored route (`fm-procevent.sh`/`fm-procevent-when.sh`, called by
`bin/agents/eindri-watch.sh`) resolves the same state with the same output.

**What remains for the next errand, said plainly:** `fm-teardown` and `fm-watch`
are still gods (the engine does not own their landed-work gates or the watcher),
and the Utgard seat road still rides `bin/agents/einherjar-spawn.sh` until `container.py`
owns the sandbox.
### 7.3 The config layer — load with schema, refuse loudly (plan 58, Phase 7)

`src/ymir_runtime/config/` validates every config the runtime reads against a JSON
Schema in `config/*.schema.json` BEFORE a value is trusted. A shape fault is a
loud refusal naming the KEY and the FILE; a config with no registered kind is
refused, never returned unvalidated. `load_config(path)` is the one entry
(`load.py` · `schema.py`).

```
kinds[5]{kind,schema,readers}
  "agents.yaml","agents.schema.json","bin/fleet/agents-config.sh · bin/fleet/dispatch-profile.sh · bin/model/local-model-lock.sh · bin/agents/einherjar-spawn.sh"
  "cron.yaml","cron.schema.json","bin/time/nornir-cron-start.sh · systems/snotra/services/cron/hall-snapshot.sh"
  "fleet.json","fleet.schema.json","bin/fleet/topology.sh · bin/agents/eindri-route.sh · bin/bridge/mcp-gateway.sh · bin/model/model-placement.sh · bin/model/rail-resolve.sh"
  "eindri-dispatch.json","eindri-dispatch.schema.json","bin/fleet/dispatch-profile.sh"
  "grants.yaml","grants.schema.json","src/ymir_runtime/grants.py · bin/gates/checks/ymir-config-check.sh"
```

Three invariants JSON Schema cannot state are semantic checks in `load.py`: an agent
name must be a rostered figure (`.agents/agents/` is canonical), the fleet
`heart` must be a declared host — a registry naming a host that is not itself is
refused when the host is known — and every grant must obey the realm law (see
§7.4).

The door `bin/gates/checks/ymir-config-check.sh [examples|validate <file>…|kinds]` picks the
engine venv, prints TOON, and exits **0** every config valid · **1** a config
refused · **2** usage · **3** the validator is missing. The engine's own module CLI
is `python3 -m ymir_runtime.config`, so the four-verb interface is unbroken; the
lifecycle smoke test gains a `config` check over the shipped shapes.

**Unschematized, named not implied:** `config/model-catalog.yaml` and
`config/app-repos.yaml` are read by the runtime but carry no schema yet — they are
the next starting set, not an oversight.




### 7.4 The grants law — explicit, signed, cross-operator shares (plan 58)

Plan 42 federates ONE operator's machines; *Several Ymirs, one company* federates
**several operators' Ymirs**, each with its own private hoard, cooperating on a
company project. That crosses the realm law (Rule 05), so a shared company
namespace is an **explicit grant** between operators — never a blanket merge. The
registry shape is the config kind `grants`; the law is `src/ymir_runtime/grants.py`.

```
grants_law[4]{rule,enforced_by}
  "signed per Heimdall","a GRANT THAT CROSSES OPERATORS is refused without a signature from EACH party's Heimdall, named in the refusal"
  "a card that says signed is signed","a party whose card.signed is true must have its own Heimdall's signature (card claim and registry can never disagree)"
  "no foreign signer","a signature must come from one of the two parties; a Heimdall outside the grant may not sign"
  "no self-grant","a grant naming one Heimdall on both sides is refused"
```

The `card` block is deliberately the SAME shape as the shared A2A agent-card
contract (`packages/contracts` `AgentInterface`: protocol · endpoint · signed),
so the grants law and the typed card speak one contract, never a second. The data
lives in the hoard (`hodd/identity/grants.yaml`, `default_registry()`); the schema
and validator travel with the code. A machine with no registry has no grants.

The door is `python3 -m ymir_runtime.grants [check|signers|default]`; the config
door reaches the same check as
`bin/gates/checks/ymir-config-check.sh validate <grants.yaml>`. Proven offline by
`tests/e2e/several-ymirs-foundation-proof.sh`.

### 7.5 The namespace-scoped journal (plan 58, Several Ymirs)

Plan 51's outbox/reconcile/fold trio already carries offline writes to the heart.
This feature scopes an entry to a **company namespace**: `bin/records/journal-append.sh
--namespace <ns>` adds an `ns` field, and `bin/records/journal-receive.sh` folds an entry
with `ns` into `journal/folded/<ns>/<host>.jsonl` while an entry without one folds
into `journal/folded/<host>.jsonl` as before. A company project's entries are thus
scoped by **operator (host) + namespace** and never merged into a peer's lineage.
The format is extended, never mutated: an entry without `ns` is the operator's own
and reads exactly as it always did. The cross-operator well share and the Óðrerir
company view ride later errands; the foundation is the scoping itself.

### 7.6 The dispatch table — role → figure → model → seat (plan 58, Part 1)

Plan 58's language table puts the rule plainly: **Dispatch — role → figure →
model → seat: Python + YAML; a decision table belongs in data, not in a
1000-line script.** `src/ymir_runtime/dispatch/` is that decision, read as data:

```
dispatch[4]{module,owns}
  "table.py","`.agents/roles.yaml` (canonical, shipped by #223): role → figure · craft · tools · keywords · dispatch. Declares no role; an unrostered figure or a table claiming `model_from` other than `hoard` is a loud refusal"
  "registry.py","the hoard's model, read at runtime from `$YMIR_HOME/config/agents.yaml` (schema-validated by the config layer); a human model REQUEST is resolved by `bin/model/model-resolve.sh` and its TOON is read back — never re-implemented"
  "resolve.py","one errand → one `Resolution` (role · figure · craft · tools · model · harness · effort · seat · kind, with provenance)"
  "__main__.py","`python3 -m ymir_runtime.dispatch [resolve|roles|choose|request]` — the layer's own door face"
```

**The seat type is not re-decided.** `resolve()` reads the `Isolation: herdr|utgard`
declaration through `container.declared_from_brief` (the one owner of that parse),
so a brief cannot be read two ways; an explicit `--isolation` wins, exactly as the
engine's own flag does. The module launches nothing — `seat()` still owns the seat.

**The engine's CLI gains a `dispatch` verb** proving the resolution without adding
a fifth verb to the four-verb interface:

```bash
bin/engine/ymir-engine.sh dispatch developer --toon            # role → figure/model/seat
bin/engine/ymir-engine.sh dispatch --task "write the campaign" --kind ship
python3 -m ymir_runtime.dispatch roles                  # the table, TOON
python3 -m ymir_runtime.dispatch request "qwen 3.6 iq3" # the fleet registry's answer
```

**The two refusals, both naming the key (the config layer's voice):** an unknown
role/figure lists every name the table knows; an absent hoard config names
`agents.<figure>.model` and the exact path. A model value is never carried by the
tree — two hoard YAMLs resolve two different models with the tree untouched.

**What stays with the shell doors.** `bin/agents/eindri-role.sh` (the chooser) and
`bin/model/model-resolve.sh` (the model-request loop) remain the doors the shell
surface uses; the Python layer reads the same data and calls the same resolver,
so neither is forked. `bin/agents/eindri-role.sh` may become a thin adapter over this
layer in a later pass (the strangler), as the config layer's doors did not need to.

### 7.7 The state crafts — one implementation, thin shims (plan 58)

Plan 58's `state/` shape is real: `src/ymir_runtime/state/` holds the four
correctness-critical crafts as deep modules, and the shell that used to own them
is a thin shim. The Python owns the rule; the shell owns its name and its line.

```
state[4]{module,owns,shim}
  "lock.py","Gleipnir: state-dir · lock-path · owner · pid-alive · reap · acquire · release, with the harness-ancestry session pid and the /proc starttime that makes pid reuse read as death","bin/vault/gleipnir-lock-lib.sh"
  "runes.py","the append-only chained ledger: head · escape · fold (prev + \\n + base) · flock · append; never rewrites, never truncates","bin/records/runes-append.sh"
  "envelope.py","the durable wrapper state files travel in: kind · id · created · payload, encoded as key=value meta or one JSON object, written atomically (temp + os.replace)","—"
  "queue.py","the durable wake queue: the TSV <epoch>\\t<seq>\\t<kind>\\t<key>\\t<payload> line, cleaned fields, the seq file, one O_APPEND write","bin/time/brokk-wake-lib.sh (fm_wake_append · fm_wake_queued_keys_locked)"
```

The door is `bin/records/ymir-state.sh` (picks the interpreter, sets `PYTHONPATH` to the
tree, execs `python3 -m ymir_runtime.state`); exit codes are the module's own —
**0** ran/condition true · **1** condition false or IO failed · **2** usage. A shim
that cannot reach the door fails **loud** (`bin/vault/gleipnir-lock-lib.sh` refuses
non-zero), so a wake or a lock is never dropped silently. The npm `files` array
ships `src/`, so a packaged install carries the door and its module together.

**Parity is the proof, not the assertion.** `test_state.py` is the unit suite
(beside the modules) and `test_state_parity.py` runs the shim against the shell it
replaced (kept verbatim under `src/ymir_runtime/tests/fixtures/state/`): the lock
cycle, the rune append, and the queue append are byte-identical, the ledger still
chains, and the live readers resolve the same path, owner, and starttime.
### 7.8 The living rail resolver — where models come from, resolved once (plan 51 Parts 9a/9b/9c)

The rails are a LIVE set, not a single point: models come from whichever strong
box is CONNECTED at the moment (heimdall · whynot · omarchy), and a box that
drops out of the tailnet drops out of the lane — a lane reroute, never an outage.
The WHERE-MODELS-COME-FROM rule now lives ONCE in `src/ymir_runtime/fleet/rail.py`,
reached by the door `bin/model/rail-resolve.sh`; every surface that states a rail URL
calls it, and none restates one.

```
fleet_rail[5]{piece,owns}
  "rail.py","the private registry ($YMIR_HOME/hodd/data/fleet.json, never shipped): the strong boxes are its `rails` list, else its `ear` list, else its `forge` hosts — a box not declared is never invented"
  "liveness","`GET /health` first (keyless, cheap), then `GET /v1/models` with the shared key; a key refused still reads ALIVE — only the served set is unknown"
  "the answer","rank first-alive → the serving `http://<box>:8080/v1`; with an alias, the first live box that SERVES it. Every rail down, or no live box serving the name, is a DECLINED answer (exit 1) — never a fake URL"
  "the key","a REFERENCE — the env `LLAMA_SWAP_API_KEY` (env → the hoard vault → pi auth.json); the value is read only to ask a rail what it serves, and is never emitted"
  "the door","`bin/model/rail-resolve.sh resolve|status [--json]` → `python3 -m ymir_runtime.fleet`; TOON for a human, `--json` for callers"
```

**Who calls it.** `bin/model/model-placement.sh` (the ranked rails + reachability),
`bin/agents/eindri-route.sh` (a model errand follows the live set, first-alive at its
head), `bin/gates/checks/model-alias-check.sh` (an alias is verified against the RESOLVED
provider — a seat's name resolves against whichever box serves),
`systems/snotra/services/ear/snotra-transcribe.sh` (the ear's summaries ride the live rail),
`bin/bridge/mcp-gateway.sh` (a `rail` verb and a `rail` row in `status`; the rail is
never an MCP upstream — the upstream map is handed to the engine verbatim), and
`bin/bridge/mcp-config.sh` (the resolved rail under the config's `ymir` block, advisory
metadata a harness ignores). `config/fleet.json.example` and `fleet.schema.json`
carry `rails` and `ear`, so a registry names its strong boxes explicitly (Part
9c's own word: one set serves the models and the ear).

The unit suite is `test_rail.py` — a synthetic registry and a scripted probe: one
box up and one down → the up one serves; both down → declined — and
`.agents/tests/rail-resolve.test.sh` proves the door against a stub rail.

## 7.4 The first god-seams — the arm and the landed gate (plan 58, Phase 5, 2026-09-27)

Phase 5 is "split the gods, delete the twins", **one god per PR**. Two of the
three seams landed in this change; the third is named below.

**The watcher god — Sýn's behaviour is the engine's.** `bin/pi/syn-watch.sh` carried
the arm's whole judgement in 409 lines of bash, while the vendored watcher
(`.agents/backend/fm-watch.sh`, 1962 lines) carried a second, drifting copy of the
same questions over the same record. The judgement now lives ONCE in
`src/ymir_runtime/watch.py`: the lease (`pid`/`starttime`/`gen`/`mode`/`session`),
the heartbeat, the `up`·`idle`·`stale`·`down` verdict, the session-owner read
(asked of `bin/vault/gleipnir-lock-lib.sh`, never re-derived), the raise grammar
(`.wake-queue` with its content-hash flood brake, `*.signal`, `*.check`,
`.watcher-stop`), and the delivery slot + journal. `bin/pi/syn-watch.sh` is a thin
door into it (`exec bin/engine/ymir-engine.sh watch …`), keeping the exact CLI, the exact
TOON row, the exact stderr remedies, and the exact exit codes; the systemd unit is
unchanged (`ExecStart=/bin/bash <bin>/syn-watch.sh run`), because the door `exec`s
the interpreter and keeps the same pid.

```
arm[6]{verb,what,proven_by}
  "status [--detail]","lease/verdict/row from the engine","tests/e2e/arm-service-proof.sh proof"
  "start","unit first, else a detached daemon, then wait for a live lease","arm-service-proof.sh proof+systemd"
  "stop","unit stop plus the lease holder's TERM, then prove it let go","arm-service-proof.sh proof"
  "restart","stop then start","arm-service-proof.sh systemd"
  "run [--emit]","the one loop; --emit is the pre-service probe shape",".agents/tests/syn-watch-arm-silent-exit.test.sh"
  "session_owner","the lock law asked of bin/vault/gleipnir-lock-lib.sh","the arm tests' session cases"
```

**The teardown god's landed gate — `landed.py`.** The gate that decides whether a
worktree may be discarded (uncommitted changes, remote reachability, a merged PR
whose head contains the local work, the content-in-default fallback) is now
`src/ymir_runtime/landed.py`, reached by `python3 -m ymir_runtime landed <wt>` and
by `stop --remove-worktree --require-landed`, which REFUSES to remove a worktree
whose work has not landed, naming the proof that said so. Every uncertainty
(a gh error, an unresolvable default branch, a merge it cannot compute) is a
refusal, never a guess — the vendored gate's fail-safe posture, kept.

What the engine does NOT yet do with it, said plainly: the vendored
`fm-teardown.sh` still holds its own shell copy of the gate, because its suite
(`.agents/tests/fm-teardown.test.sh`) **cannot run on this tree at all** — it
drives `$ROOT/bin/backend/fm-teardown.sh`, and `.agents/bin/` was never vendored. Blind
repointing without that suite is the gamble the plan forbids, so the repoint rides
the next errand, with the suite made runnable first.

**The Utgard seat road — still unbuilt, and it says so.** `container.py` owns the
decision and the refusals (a declared `utgard` with no engine or no image is a
loud refusal, never a silent downgrade) but not the launch: `isolation=utgard`
still returns exit 4 and the old road (`bin/agents/einherjar-spawn.sh`) keeps it. This is
the plan's own Phase 5 honesty clause, and it rides its own PR.

## 8. Context sources

At stage 6 the digest injects, each delimited with an explicit `ABSENT` marker:

| Source | Purpose | Absent means |
|---|---|---|
| `data/realm.md` | active realm | digest defaults realm to `wayof` (when the tenant is seated) |
| `data/operator.md` | Allfather voice, working style, standing rules | use built-in defaults |
| `data/projects.md` | realm project registry | rebuild from realm `projects/` |
| `data/learnings.md` | curated operational facts | no curated facts yet |
| `svartalfaheim/<realm>/HOOD.md` | the holdings map (private hoard + realm seat) | `hood` printed ABSENT; seat not carved yet |
| `docs/masterplan.md` | open forge orders (counted, not dumped) | `open forge orders` omitted |

Absence is meaningful: **an absent file is never confused with an empty-but-present one.** The fleet digest additionally reads `state/*.meta` and the bounded `state/*.status` tail; the wake drain reads `state/.wake-queue` and `state/*.decision`.

## 9. Runes and Rödd

- **Runes** (`bin/records/runes-append.sh`): append-only chained JSONL under `hodd/memory/runes_audit.md`. Each entry folds the previous checksum into its own (`"prev"` field), so a line cannot be altered or removed without breaking every later line. CLI/library: `runes-append.sh <actor> <event> [--order Wxxxx] [--realm R] --message "…"`; exit 0 appended, 1 IO error, 2 usage. The chain is owned by `src/ymir_runtime/state/runes.py` through `bin/records/ymir-state.sh`, and `bin/records/runes-append.sh` is a **thin shim** over it — locked with `flock` on `state/runes.lock` so concurrent writers cannot fork the chain, and proven byte-identical to the shell it replaced. **Never rewrites, never truncates.**
- **Rödd** (`bin/agents/rodd-operational-input.sh`): the structured wire between the primary and workers. Form `U+2063 RODD_OP: v1 <kind>: <body>`; kinds `session-start watcher turn-end-guard away-supervisor launch-brief branch-outcome` plus the `from-brokk` carrier. CLI `encode|kind|classify|body`; the `.pi` and `.opencode` adapters call it rather than re-parsing the wire. This file is the **single owner** of the protocol; callers must never re-parse it.

## 10. Restart semantics

Restart is a non-event: **durable `data/` + `state/` + live backend inventory are authoritative.** No memory is carried in-process.

| On restart | Behavior |
|---|---|
| A new harness opens | Sága runs; Gleipnir reclaims a dead-pid lock; stages re-emit |
| Session process replaced (`/new`, `/resume`, `/fork`, reload) | Pi binds a new live generation so monitoring re-arms without restarting Pi; stale callbacks no-op |
| Cron loop died / host rebooted | the Sága session-start stage 5 restarts it; `state/.cron-fired` date guards prevent a double-run that day |
| Worker pane gone | `Vör` reports `unknown/none` with `backend target gone`; the meta/worktree persist |
| Supervision was armed and the watcher is stale | Turn-end guard exits 2 and re-prompts; recovery is to re-arm via the extension |
| Digest already taken this lock (`clear`/`compact`) | the runner re-emits the HEAD only (`--head`) — never the stages, never the sections |

## 11. Environment reference

| Variable | Used by | Default / meaning |
|---|---|---|
| `BROKK_HOME` | all | private home; defaults to `BROKK_ROOT_OVERRIDE` |
| `BROKK_ROOT_OVERRIDE` | all | tracked code root |
| `BROKK_DATA_OVERRIDE` | Sága, Erindi, Einherjar, jobs | `$BROKK_HOME/data` |
| `BROKK_STATE_OVERRIDE` | all | `hoard_state_dir` (`$YMIR_STATE_DIR` → `$YMIR_HOME/state`) |
| `BROKK_CONFIG_OVERRIDE` | Hamr, Nornir, Einherjar | `$BROKK_HOME/config` |
| `BROKK_SESSION_PID` | Gleipnir, adapters | live harness pid bound into `state/.lock` |
| `BROKK_REALM` | Sága, jobs | realm; else `data/realm.md`; else `way-of` |
| `BROKK_PROC_ROOT_OVERRIDE` | Hamr | `/proc` override (tests) |
| `BROKK_PI_HARNESS` | Hamr | `pi-signed` distinguishes signed Pi |
| `BROKK_SESSIONSTART_INELIGIBLE` | runner | `1` ⇒ Pi prerequisite stand-down (exit 3) |
| `BROKK_BACKEND` | Einherjar | `tmux`/`herdr`; else `config/backend`, `TMUX`, `HERDR_ENV` |
| `BROKK_TMUX_SESSION` | Einherjar | tmux session name (default `brokk`) |
| `BROKK_PAUSED_VERB` | Erindi, Vör | status verb for deliberate idling (default `paused`) |
| `BROKK_WATCH_POLL_SECONDS` | Sýn | watcher poll interval (default 5) |
| `BROKK_WATCH_HEARTBEAT_STALE_SECONDS` | Sýn | staleness threshold (default 60) |
| `BROKK_WATCH_INLINE` | Sýn | `1` keeps the watch loop inside `bin/pi/syn-watch-arm.sh` (the pre-service shape; a probe) |
| `BROKK_WATCH_DAEMON_GRACE_SECONDS` | Sýn | seconds the client waits for a re-seated arm before crying `stale:` (default 15) |
| `SYN_WATCH_UNIT` | Sýn | the unit `bin/pi/syn-watch.sh` reports/starts (default `ymir-syn-watch.service`) |
| `BROKK_WATCH_PREDECESSOR_ARM_PID` | Sýn/Gná | watch generation identity |
| `BROKK_WATCH_ARM_SCRIPT` | Gná | arm script path override |
| `BROKK_PI_ARM_READY_TIMEOUT_MS`, `BROKK_OPENCODE_ARM_READY_TIMEOUT_MS` | adapters | arm readiness timeout |
| `BROKK_PI_ARM_SLOW_TIMEOUT_MS` | Gná (Pi) | total wait for a still-running successor arm before it is retired and replaced (default 120000) |
| `BROKK_WATCH_ARM_RETIRE_TIMEOUT_MS`, `BROKK_WATCH_REARM_RETRY_{BASE,MAX}_MS`, `BROKK_WATCH_REARM_RETRY_LIMIT` | OpenCode Sýn | re-arm retry tuning |
| `BROKK_CRON_LOG_MAX_BYTES` | Nornir | log rotation (default 1048576) |
| `BROKK_RUNES_FILE` / `_DIR` / `_LOCK` | Runes | ledger/lock overrides |
| `BROKK_BRIEF_DIR`, `_MAX_ORDERS`, `_MAX_RUNES` | Sága briefing | output dir and bounds |
| `BROKK_GIT_SYNC_MODE` / `_REMOTE` / `_TARGETS` | Yggdrasil job | `fetch`/`push`, remote, repo list |
| `BROKK_BACKUP_DIR`, `BROKK_MEMORY_ROOTS`, `BROKK_MIMIR_DB`, `BROKK_MEMORY_PRUNE`, `BROKK_MEMORY_PRUNE_DAYS` | Muninn | backup and prune controls |
| `BROKK_YGGDRASIL_ROOT` | Huginn | external, read-only worktree root (`~/.Yggdrasil`) |
| `VORDR_SESSIONSTART_SUPERVISOR_PID` | Vörðr | supervisor identity passed to the child |

## 12. Production acceptance criteria

From plan 29 §8, restated as the runtime's testable contract:

1. Launching a verified harness in `BROKK_HOME` makes the agent respond **as Brokk** and address the operator as **Allfather**, before any tool call.
2. The digest is injected **before the model's first turn** on a run-tier harness, and a nudge appears on a nudge-tier harness.
3. The digest contains all eight stages; a truncated startup names exactly which stage never ran.
4. Context sources appear delimited, with explicit `ABSENT` markers.
5. **Cron jobs are running after session start**; `bin/time/nornir-cron-start.sh` is idempotent and reports why if it fails.
6. A lock-refused session is read-only: no spawn, steer, merge, drain, or repair.
7. Brokk can spawn an Eindri through `bin/agents/einherjar-spawn.sh` into a Yggdrasil worktree sealed by Utgard, supervise it, and deliver a PR/local merge through the Glitnir human gate.
8. Restart is a non-event: durable `data/` + `state/` + live backend inventory are authoritative.
9. No platform backend order was started before the frontend gate (plan 29 §4) went green.

Additional runtime invariants that must hold:

- Every script is `bash -n` clean and smoke-tested; every failure reports a plain reason, never a silent fallback.
- The lock binds to the live session pid via `BROKK_SESSION_PID`.
- The turn-end guard is inert until the first successful arm writes `state/.supervision-armed`.
- The arm is a standing service: `bin/pi/syn-watch.sh status` exits 0 (`up` or `idle`) while the lease is live and the heartbeat is fresh, and non-zero on a gap; a killed arm returns (systemd `Restart=always`, or the thin client re-seating it).
- `rodd-operational-input.sh` is the single owner of the wire; callers never re-parse it.
- `runes-append.sh` never rewrites or truncates; the chain stays unbroken.
- A scout spawn never carries `--mode`; a relaunch re-derives kind/mode from `state/<id>.meta`.
- Dispatch on an unverified adapter is fail-closed.
- **The install is role-selected.** `bin/engine/ymir-install.sh` resolves the role
  before its step chain and gates every role-owned step; a component the
  machine's roles do not own is a SKIP naming the owning role, and an unknown
  `--role` is refused. The same role picks the boot set
  (`bin/engine/ymir-autoboot.sh`), the cron gate (`config/cron.yaml` `@role`), and the
  MCP config (`bin/bridge/mcp-config.sh`).
- **No mocks, no examples, no placeholders** in the shipped runtime.

## 13. Operations cheat-sheet

```bash
# Seat Brokk (once per session; the harness usually injects this already)
bash bin/time/saga-session-start.sh

# Route/emit a digest for a specific open source
bash bin/time/saga-sessionstart-run.sh --source compact

# Harness detection
bash bin/fleet/hamr-harness.sh                 # own harness
bash bin/fleet/hamr-harness.sh eindri          # configured Eindri harness
bash bin/fleet/hamr-harness.sh eindri-model    # optional model token

# Cron spine
bash bin/time/nornir-cron-start.sh --status
bash bin/time/nornir-cron-start.sh
bash bin/time/nornir-cron-start.sh --stop

# Worker lifecycle
bash bin/agents/erindi-brief.sh T42 my-repo --mode direct-PR
# edit data/T42/brief.md, replace {TASK}
bash bin/agents/einherjar-spawn.sh T42 projects/my-repo --mode direct-PR --isolation auto
bash bin/records/vor-crew-state.sh T42

# Audit
bash bin/records/runes-append.sh brokk order.completed --order W0031 --realm way-of --message "…"
```

## Maintaining this

- **Owner:** Brokk. **Sources of truth:** the script headers under `bin/` (exact interfaces), `docs/plans/29-brokk-distro-runtime.md` (the plan), `AGENTS.md:6` (the mandate).
- **When a script's interface changes, update this doc in the same change.** The header is the interface; this doc is the map.
- **When the digest gains or loses a stage**, update §3 and the acceptance criteria count in §12, and reconcile plan 29 §6 (which lists a 9th `NETWORK CHECKS` stage not yet implemented).
- **When a new Nornir job ships**, add a row to §6 and to `config/cron.yaml`.
- **Verification loop:** `for f in bin/*.sh; do bash -n "$f" || echo "FAIL $f"; done` for syntax; `jq . config/eindri-dispatch.json` and `jq .` on each adapter JSON for parse; then a live session start to confirm stage 7 reports the cron running.
- **Cross-check:** `norse-naming.md` §3.2 must list exactly the runtime figures this doc describes.

**rename sweep (2026-09-12).** The `galdr` -> `galdr-ymirsystem` rename corrected a stale compliance path inside `bin/time/saga-session-start.sh`; behaviour unchanged.

### The rename sweep broke governed paths, not just prose (2026-09-12)

`bin/time/saga-session-start.sh` prints the governed-path map, and it carried
`smidja-factory-factory` — a rename artifact. The same wrong token sat in
`AGENTS.md`'s `governed[]` table and in the pretool guard's own `asset_for`
pattern, so the smidja rule stopped matching and protected nothing, silently.

Corrected here and in six other files. A `governed` check now resolves every
path in the table (`compliance-check.sh`), because a governed path that does not
exist fails open — the worst shape a guard can fail in.

### The realm default is `wayof` (2026-09-12)

`bin/time/saga-session-start.sh` derived the realm from `data/realm.md` and then fell
back to `way-of` — a retired multi-tenant name. It now falls back to `wayof`, the
company container this platform actually has, so the digest reads
`svartalfaheim/wayof/.env.realm` for the realm's environment rather than a
directory that no longer exists.

The digest reports the realm env as either present or `ABSENT`; it never prints
the values. Where those values come from and how to set them:
`svartalfaheim/wayof/SECRETS.md`.

## Where the runtime looks (after migration 0004)

The home is split in two, and every resolver follows it:

```
$YMIR_HOME/
├── hodd/            secrets · identity · docs · data · memory (the ledger) · AGENTS.md
└── svartalfaheim/   <realm>/{workspace/{personal,company/…},memory,runs}
```

- `bin/vault/hoard-lib.sh` → `hoard_root` = `$YMIR_HOARD`, else `$YMIR_HOME/hodd`.
- `bin/skuld/realm-lib.sh` → root `$YMIR_HOME`; the realm marker is read from
  `hodd/data/realm.md`, and the realms live under `svartalfaheim/`.
- **One resolver, every script** — `ymir_home_root` (env → the recorded choice in
  `~/.config/ymir/home` → the ONE documented default). A script must **not** carry
  its own default path: a literal `$HOME/Documents/…` both drifts from the recorded
  home and, in `bin/desktop/smidja-board.sh`'s case, *won over* the resolver because it set
  `YMIR_HOME` before the call, pinning the machine to a dead path. `bin/records/runes-append.sh`
  (the ledger), `bin/engine/ymir-validate.sh`, `bin/desktop/smidja-bootstrap.sh`, `bin/desktop/ymir-style.sh`,
  `bin/time/saga-session-start.sh`, `bin/bridge/mimir-bridge.py`, `bin/host/bootstrap-macos.sh` and
  `.agents/skills/lifecycle/smoke_test.sh` now resolve through the lib (2026-09-20).
- `bin/forge/gjallarhorn-expose.sh` — the tunnel **domain and suffix are the operator's**,
  read from `$YMIR_HOME/config/tunnel.env` (env wins); the public tree carries no
  operator domain as a default.
- The Sága digest reads the realm env and the realm's HOOD file from
  `$YMIR_HOME/svartalfaheim/<realm>/`, never from the checkout.
- The daily briefing writes into the realm's `workspace/memory/daily/`; memory
  housekeeping walks `.agents/memory`, the hoard's `memory`, and the realm's.

Why it matters: an installed runtime (npm) may live in a read-only package
directory, so **nothing private or writable may be resolved relative to the
scripts**. Both resolvers are home-based for exactly that reason.

---

## The seat, the process, and the helm — one runtime model (2026-09-28)

**A dated appendix (append-only), the doctrine the churn taught.** Three different
beings, named once so the machine never confuses them:

```
seat_model[4]{being,what_it_is,implications}:
  "session","a durable log identity — the seat's *.jsonl saga, resumable","one session may wear MANY pids across restarts; a restart = a NEW pid, and re-seating is required to regain the helm"
  "pid","a process at an instant; numbers are REUSED after death","a pid in a lock/marker is only trustworthy with a liveness+identity check (kill -0 /proc + the cmdline mark)"
  "helm","the machine lock — ONE pid at a time is the seated primary","per-pid claim, never per-session; a stale .seated marker (dead pid) is a lie the wards must catch; Phase 0c: no process takes the helm from a living owner; the seated primary re-asserts on restart"
  "the watch","the standing arm — a systemd pid with a lease, session-independent","cannot lose the helm because it never held one; the arm's continuity is lease-based, not lock-based"
```

Errands weave all three: task-id ↔ pane ↔ one live pid while seated, and always a
durable record (status · inbox · report) that outlives the pid — the inbox road
answers an errand whose body has already ended. `bin/agents/eindri-send.sh`'s pane
prompt may fail on an ended pane; the durable inbox is the always-true lane.

galdr-reread: the naming map's Sýn + the harness-integration arm section.

## 2026-11-04 — a worker loads ONE extension tree, named explicitly

Measured the hard way: four Eindri were written into Yggdrasil worktrees on herdr and every pane answered
with 43 load errors — `Tool "constellation_list" conflicts with …/.yggdrasil/<id>/.pi/extensions/…` — while
the dispatcher printed `spawned`. The seat's `~/.pi/agent/settings.json` names the **primary** checkout's
extensions tree absolutely; Pi also discovers the project tree under the working directory. Run from
`~/ymir` those are one canonical path and Pi dedupes; run from a worktree they are two, so every extension
registered twice and Pi refused all of them. RULES/13's law — one home per extension, two load paths seats
nobody — broken by the launch road itself, not by a stray file.

The mend lives in `bin/agents/einherjar-spawn.sh`:

```
pi_ext_args <cwd>     # every extension under <cwd>/.pi/extensions, one -e each (dirs by index.ts)
pi|pi-signed launch   # pi --model … -ne$(pi_ext_args "$LAUNCH_CWD") "…brief…"
```

- **Discovery is OFF** (`-ne`) and each extension is named once, from the **worker's own worktree** — so a
  worker can never run the primary checkout's tool code.
- **The npm packages are re-stated** (`-e npm:<pkg>` from the seat settings' `packages[]`), because
  `--no-extensions` also disables package discovery; a silent loss of `pi-mcp-adapter` would be a second
  false green.
- **A `spawned` line is not a running agent.** The same rule as the 2026-10-24 opencode seats: a dispatcher
  proves a pane exists; only a status line proves an Eindri is working. The launch of a Pi worker therefore
  must be read back from `state/<id>.status`, never trusted from the success line alone.

## 2026-11-05 — ONE launcher generator, and a spawn is not a seat until the agent list says so

The 2026-11-04 mend above fixed the **shell** road and left the **engine** road building its own pi line —
`src/ymir_runtime/harness.py::build_launch_command` composed `pi --model … "$(cat …)"` with no `-ne` and no
`-e` at all. Since the engine is the ordinary road (`state/<id>.meta` carries `engine=ymir_runtime/phase1`),
every engine-seated worker still inherited the primary checkout's extension tree through
`~/.pi/agent/settings.json` **and** discovered the worktree's own — the same duplicate-tool crash, the same
dead errand, one layer deeper. Two launchers for one shape is the fault; the shape now lives in exactly one
place:

```
bin/seat/pi-launcher.sh extensions <cwd>   # -e … lines, one per line
bin/seat/pi-launcher.sh print  <cwd> [--model M] [--thinking E] [--brief F]
bin/seat/pi-launcher.sh write  <cwd> <out-script> […]
```

- **Both roads call it**: `bin/agents/einherjar-spawn.sh` (shell) and
  `src/ymir_runtime/harness.py::build_launch_command(selection, brief_ref, launch_cwd)` (engine). The door
  refuses a cwd that holds no `.pi/extensions` tree — a pi seat with no doors open is not a seat.
- **`YMIR_PI_SETTINGS`** names the settings file whose `packages[]` are re-stated (default:
  `~/.pi/agent/settings.json`), so a seat whose packages live elsewhere — and a deterministic test — can say
  where they are instead of inheriting one machine's list.

**And the second half: the proof.** A `spawned … target=<pane>` line used to be printed for an errand whose
pane held a bare shell while the agent had come up in a different pane entirely (measured 2026-11-05: the
record said `wQ:p1`, the agent stood in `w3:pS`). The record is a claim; the agent list is the evidence, so
both roads now ask one door after the launch:

```
bin/seat/seat-prove.sh <pane> <cwd> [--backend herdr|tmux] [--settle N]   # "<pane>\t<state>"
```

It reads `herdr agent list` through `bin/seat/herdr-agents.py --find` (the one reader — a pane is not an
agent) and, on tmux, the pane's own foreground command. Three outcomes, and no fourth:

- **proven in the chosen pane** → `seat=yes`, `seat_state=<working|idle|…>`;
- **proven in another pane** → `seat=yes` and `window=<the pane the agent actually stands in>`, with
  `seat_note` saying the record followed the agent rather than the pane the spawn chose;
- **unproven** → the engine raises and the shell road exits 3: `state/<id>.status` gets
  `failed: the launch produced NO agent — pane <id> …`, the meta records `seat=no`, Gná carries the word
  (`bin/notify/send.sh`), and the dispatcher never prints `spawned`. A half-seat is worse than none.

## 2026-11-06 — Utgard grows a workshop: the box, and the third isolation shape

**The gap this closes.** Yggdrasil gives a run its own files; herdr gives it a pane; Utgard *run* gives it a thirty-second
sealed command (`--rm`, read-only rootfs, no network, 512m, 1.0 CPU). None of those gives a **routine** run a floor of
its own, so a routine run shared the operator's `$HOME`, git identity and rail key. `apps/smidja/smidja_modules/permissions.py`
says it plainly: *"'tools:' is a capability list, not a sandbox."*

**The three isolation shapes, and which to choose (this REPLACES nothing; it completes the table):**

| shape | what it protects | cost | choose when |
|---|---|---|---|
| herdr | the workspace you are living in | a pane | ordinary work in a worktree — still the default
| `utgard run` | the host, for 30 seconds | one throwaway container | one untrusted command, no lasting need
| `utgard box` | the host, the operator's identity, and the credential | one durable container | a run that lasts, must be entered, or must be compared against another

**The box (`bin/forge/utgard-box.sh`, `utgard box …`).** `new · list · status · enter · url · seal · pull · stop ·
start · rm · gc · build · probe`. A named container with its own volume at `/box`, its own network, TTL labels, and a
published loopback port. Work goes in by `docker cp` (`--repo`) and comes out by `box pull` — a **copy, never a mount**,
so nothing inside can write home.

**The door (`bin/forge/utgard-box-door.py`) is the whole security argument.** An HTTP proxy with an allowlist of *names*
that mean nothing outside it (`rail`), which **injects the rail credential**. The box therefore holds
the four-letter word `door` where the rail key would be, and no secret at all; a compromised box has nothing worth taking. Every
other name is refused in words, which is also how `box probe` proves the law.

**Three seals, and the seal is MEASURED.** `none` (no network), `door` (the door only), `open` (the internet — declared,
labelled, printed at `new`). Docker labels are immutable once a container exists, so `box seal` re-shapes the attachments
and then reads the seal back off `.NetworkSettings.Networks`; `box list` and `box status` derive it the same way. A label
that could lie about a seal was never a seal.

**The fault found on the way, and it is not about boxes.** A container on this host **cannot reach any host service** —
not :22, not :8080, not a scratch listener. `ufw` is active with `DEFAULT_INPUT_POLICY="DROP"` (`/etc/default/ufw`), and
container→host is INPUT, which Docker's own rules do not open. The doors therefore share **one named network with a fixed
subnet** (`utgard-door-net`, the subnet from `UTGARD_BOX_DOOR_SUBNET`), so the operator's rule can name one subnet and one
port, and nothing else. `box probe` prints that exact line — this document does not carry the address, by law (RULES/39).

**Printed, never applied.** `box new`, `box seal` and `box probe` print it; nothing runs it. The ward is the operator's
(RULES/24). Until the rule exists, `box probe` reports the rail law FAIL and names the remedy — a refusal that names the
road, never a silent downgrade. The other two laws (no host credentials, one road) hold with or without it.

**Engine choices, measured.** Debian slim, not Alpine: `pi` is a node package with native dependencies and musl is where
they break. `tini` as entrypoint so a long run reaps its orphans. Build is ~1m45s. `tests/test_utgard_box.sh` proves 29
laws against a stub upstream and **never touches the real rail**; no engine, no daemon or no image is a clean skip that
exit 0s with the reason (RULES/25).

**What is still unmade, and named here so no one assumes it:** `box url` is loopback only (gate-fronting is not built);
the estate is not spread across the fleet (a box lives where its engine is); `--repo` seeds by copy and does not sync;
and best-of-N across boxes (`smidja lane`) is still plan 209's P3.

## 2026-11-06 (2) — the box grows a factory, a budget, and lanes

**P2 — Smíðja inside the box.** `utgard box factory <name>` copies the factory in (modules, config shelf, chains) and
`utgard box run <name> -- <command>` runs one command there. The image bakes `pydantic · python-dotenv · pyyaml · rich`:
a box sealed to one road **cannot reach PyPI**, and a factory that installs itself at run time would work on the host and
fail in the box — the worst kind of difference, and one the test now asserts by importing the deps inside a sealed box.

**P3 — lanes (`bin/forge/utgard-lane.sh`).** `new · run · board · list · rm`. One brief, N boxes differing in one declared
way, and a **rail lease** (`flock`) around the run — because the rail is one model on one request stream, so lanes queue
rather than thrash the swap. The board is `label · model · where · wall · last line`, and it ends in the operator's pick.
The axis, cheapest first: **the harness**, then the model, then **where the model lives** (`@local` / `@tailnet`).

**P4 — the estate.** `box estate` (both doors, who answers) and `box enter --all` (one pane per live box in one gesture),
which says so plainly when herdr is absent rather than pretending the estate is open.

**§11.1's four mechanisms, all landed:** a **budget** as part of the credential (`--budget N`, refused past the cap *with
the count*, `box revoke` to take the key back, `status` shows `spent/budget`); the estate entered at once; **two addresses
per box** (the app, and the factory that made it); and the lane axis widened to where the model lives.

**Two faults that only running could find, both silent:**

1. **A fresh Docker volume is root-owned and the door runs unprivileged**, so every charge raised `OSError`, which the door
   swallowed — and the budget then refused at the cap while reporting `0/N`. The spend is now chowned to `agent:agent`
   **before every door start**, not only when the volume is created: a volume left root-owned by an older run keeps the
   same hole. *A budget that cannot record what it served is not a budget.*
2. **Two boxes made in the same second took the same loopback port.** A port counted as free when nothing listened on it,
   but a box that has not started its server listens on nothing. Free now means nothing listens **and** no live box claims
   it by label.

**And one correction:** `box rm` reclaims the door's state volume — a spend that outlived its lane would cap the next one
for a run it never made.

**Proved:** `tests/test_utgard_box.sh` 41 pass / 0 fail; `tests/test_utgard_lane.sh` 18 pass / 0 fail; both skip cleanly
(exit 0) with no engine, no daemon or no image, naming the remedy (RULES/25).

## 2026-11-06 (3) — a box with pi and no agents is a computer with no one in it

**The fault the Allfather named:** *"none of the utgard agents works."* Measured: a fresh box had **no `~/.pi/agent`
tree at all** — no agents, no skills, no commands. The box installed the harness binary and nothing for it to be. Not a
proxy fault, not a lane fault: there were no agents in the box.

**The fix:** `utgard box new` seats the harness at birth — the seat's own `~/.pi/agent/{agents,skills,commands}` and the
project shelf at `/box/work/.agents/skills` (24 agents · 3 harness skills · 32 project skills on this seat).
`utgard box harness <name> [--from DIR] [--skills DIR]` seats it again or seats another; `--no-harness` is the deliberate
bare box.

**Three rules the implementation had to obey, each for a reason already paid for:**

1. **A tar through the door, never `docker cp`** — a copied path lands root-owned inside the container, so the agent could
   read its harness and never replace it. The tar is extracted by the box's own user: owned by the agent.
2. **Never a mount** — a mount lets the box write home; a copy cannot.
3. **Never a fetch** — a box sealed to one road cannot reach a git forge, so what it runs is what was put in. That also
   makes the harness a *deliberate* lane axis rather than a thing that drifts between runs.

**Proved:** `tests/test_utgard_box.sh` 46 pass / 0 fail (a new box has its agents; the shelf is inside; the harness is the
agent's own; `--no-harness` is bare). **Still owed, and named rather than implied:** the road (one firewall rule) and one
real `pi -p` turn inside a box asserting an answer.

---

## The estate — areas, keepers and the coverage gate (appended 2026-11-08, plan 219)

A project's work is divided into **areas**, and every area is declared in the project's OWN repository
(`areas/<area>.yaml`) in one of four states: `held` (a named keeper and evidence), `waived` (a name, a
reason, an end date), `na` (a reason), or `unheld` (nobody has it — legal, printed, and refused the
moment a change touches that ground).

**Two shelves, one law.** `.agents/areas.yaml` is the **canon**: eighteen areas, the question each must
answer, the evidence that closes it, and which of our figures may keep it. `bin/collab/kit/areas/canon.yaml`
is the **plain face** that travels into repositories that are not ours — the questions travel, the figures
stay home (RULES/48). `bin/gates/guards/areas-guard.sh` refuses drift between the two, a canon naming a
figure with no card, and then this tree's own shelf.

```
doors[5]{door,verbs,notes}:
  "bin/agents/areas.sh","canon · init · list · check · estate · brief · call · status · stop · claim · waive","the estate door. It does not fork the seat: it writes a SEATING SHIM in the home's state ($STATE/areas-estate/<project>/areas/<area>.yaml), names a house figure there, and points `bin/agents/domain.sh` at it with AREAS_SCOPE"
  "bin/agents/domain.sh","unchanged verbs","widened: reads `areas/*.yaml` as well as `systems/*/domain.yaml`, and an area's brief prints exactly what the keeper may write, from the declaration"
  "bin/gates/guards/areas-guard.sh","check","canon ↔ kit copy agreement · figures exist · fields present · then this tree's own `areas/` through the estate door. Wired into bin/gates/guards.sh"
  "bin/collab/kit/scripts/areas.sh (guest)","init · list · check · estate · paths · claim · waive","the repository's own door, stdlib python only; `claim <area> --unheld --path …` scopes ground nobody holds"
  "bin/collab/kit/scripts/gates/{areas,a2a}-guard.sh","the range","refuses a change under unheld ground, and a card that changed into something invalid"
```

**The card.** `bin/collab/kit/scripts/a2a.sh card --write` generates `.well-known/agent-card.json` from the
shelf: one skill per **held** area, `a2a` 1.0 required fields, both `url` (0.3) and `supportedInterfaces`
(1.0), a declared bearer-grant scheme. Unpublished is a printed state; loopback is a fault; a card is an
invitation to ask, never a grant.

**Project identity** — given a path, the project id comes from the registry (`clones.<host>`, then
`local_clone`, then the repo), then the repository's own git remote, then the directory name. A worktree's
basename is an errand's name, never a project's.

## The release model — the apps run from a release behind one symlink (plan 221, P0–P2)

The runtime is the tree a process was **started from**, and that tree is where hands and agents check
branches out. So the apps do not run from `~/ymir`; they run from a release, and one symlink names the
live one. Build and health happen entirely off to the side — the flip is the last act.

```
layout[4]{path,what,who writes it}:
  "~/ymir-releases/<12-char-sha>/","one commit's tree: symlinks materialised into real files, dependencies and assets built INSIDE it, a manifest naming its own sha","bin/engine/release-build.sh"
  "~/ymir-shared/","the SHARED shelf: state · logs · run (pids) · cache, plus links to the hoard and the vault. Every release links here and writes nothing of its own","release-build.sh, once"
  "~/ymir-current","a SYMLINK to exactly one release — the only thing the world may point at","bin/engine/release-flip.sh, by atomic rename"
  "~/.local/state/ymir/releases.log","one line per act: from · to · health · window · result (flipped | rolled-back | refused)","release-flip.sh"
```

```
doors[3]{door,verb,laws}:
  "bin/engine/release-build.sh <sha>","export · resolve symlinks · install dependencies · build assets · land Electron · write the manifest · link the shelf","stages under a temporary name and renames into place; a link whose target escapes the release is a REFUSAL, not a copy; retention is three, pruned BY AGE BEFORE a build"
  "bin/engine/release-health.sh <dir> [--live]","is THIS directory a release that can serve?","asks the release's own scripts (--root) and refuses a tree that does not declare it rather than executing an unknown flag; attributes each service by the serving pid's cwd and by the root the gate reports; --live raises them on probe ports (canonical + 10000)"
  "bin/engine/release-flip.sh <sha>","health first, then the link, then a watch window","ln -s <release> <link>.tmp && mv -T — ONE rename; a rm before the ln is a phase failure (§10), not a style note; a release that degrades inside the window is flipped BACK by the door, and the log says why"
```

**Why the scripts answer `--root`.** `scripts/{start,electron,raise}.sh` print the tree they resolve, so a
release is proved by **asking its own script** rather than by a caller recomputing the same arithmetic.
The health door looks for the `--root` **case arm** before it uses the flag: an older tree falls through
to its default action, and `start.sh`'s default action raises the whole hall.

**Configuration (Rule 07).** `$YMIR_HOME/config/releases.env`:
`YMIR_RELEASES_DIR` · `YMIR_CURRENT_LINK` · `YMIR_SHARED_DIR` · `YMIR_RELEASES_KEEP` · `YMIR_RELEASES_LOG` ·
`YMIR_FLIP_WINDOW`; defaults `~/ymir-releases` · `~/ymir-current` · `~/ymir-shared` · `3` ·
`~/.local/state/ymir/releases.log` · `5`. `YMIR_RELEASE_PROBE_BASE` moves the `--live` probe ports.

**Not built yet:** P3 (launchers and units re-seated to `~/ymir-current`), P4 (the scheduled updater
becoming a releaser), P5 (containers, where a runtime exists). Until P3, nothing points at the symlink.


## The seat proof waits 60 seconds — `YMIR_SEAT_SETTLE` (2026-11-10)

A spawn is not a seat until `bin/seat/seat-prove.sh` sees an agent in the pane or in the
worktree (plan 189 §18.2 — a pane is not an agent). The WAIT is that door's own value:

```
YMIR_SEAT_SETTLE   60 seconds (shipped default, the Allfather's correction 2026-11-10)
```

**One value, not two.** The default lives in `bin/seat/seat-prove.sh`; the shell spawner
(`bin/agents/einherjar-spawn.sh`) and the engine (`src/ymir_runtime/seat.py`) pass
`--settle` ONLY when the operator set `YMIR_SEAT_SETTLE`, so there is no second number to
drift. The shipped default was 25 s, which is shorter than a pi boot on a loaded rail:
the door said "no agent", the errand was recorded `seat=no` / `failed:`, its arm was never
armed, and its brief was never delivered — while the agent came up a minute later in the
very pane the record named.

**Three things follow from a proof.**

1. **A queued worker is alive.** The rail serves one resident model, so a second errand
   waits on `bin/model/local-model-lock.sh` before its pi starts. `seat-prove.sh` watches
   for such a waiter in the worktree and RESETS its clock while one stands, so the wait is
   bounded by progress and not by the wall.
2. **A failure reaches the ARM.** `bin/seat/seat-wake.sh <id> failed|adopted` writes one
   durable line into the operator's `state/.wake-queue` — the road the helm-holding session
   drains — for both seat roads. `bin/notify/send.sh` is a desktop note and is not the arm;
   it may ride along, it may not stand in.
3. **A late boot is adopted, not buried.** `bin/seat/seat-adopt.sh <id>` re-asks the agent
   reader for a record whose seat was never proven; when an agent now stands there it
   corrects the meta (`seat=yes`, the pane the agent ACTUALLY uses), arms the silence
   watch, and writes the `adopted` wake. `-—all` does it at every session start, in the
   digest's `SEATS` section.

All three ship with install and update (RULES/05): the doors live in `bin/`, the digest
section is in `bin/time/saga-session-start.sh`, which every harness runs.

## The seat closes itself — `bin/seat/seat-reap.sh` (2026-11-10)

An errand's herdr workspace is raised by `einherjar-spawn.sh launch_herdr` as
`eindri-<id>`, and its id is now RECORDED in `state/<id>.meta` (`workspace=`). Nothing
else may create that workspace without recording it: an unrecorded workspace can only
be found by its label, and a label is a string two errands can share.

**The one closer.** `bin/seat/seat-reap.sh` owns every close:

```
seat-reap.sh <id>            # that errand's seat, by recorded workspace id (then by label)
seat-reap.sh --sweep         # every agentless eindri-* whose errand is closed or recordless
seat-reap.sh --list          # what a sweep would close; closes nothing
seat-reap.sh --shell <path>  # the bare shell standing in a worktree
seat-reap.sh --install|--check   # the sweep seated per harness (pi, opencode, claude)
seat-reap.sh --verify        # the two structural faults, reported, never mended
```

**Liveness is asked, never guessed.** `bin/seat/herdr-agents.py` is the ONE reader of
`herdr agent list`; `herdr pane list` is read by this door alone (for `--shell`). The
close itself reuses `bin/seat/seats.sh close` and `herdr workspace close`, and it
re-reads the agent list immediately before the irreversible step. A live agent is
always refused; a review verdict of `return` keeps the seat.

**Who calls it**, and this list is the whole contract:

- `bin/agents/eindri-dispatch.sh` — `close`, and `review` on a terminal verdict;
- `bin/agents/eindri-arm.sh` — the close hook and retirement (a tidy seat is never a
  handoff ack: the arm holds for `state/<id>.review`);
- `bin/time/saga-session-start.sh` — the `SEATS` section, one TOON row of what closed;
- `bin/pi/syn-watch-arm.sh` — the arm road, as the helm is taken;
- `bin/forge/housekeeping.sh` — before reclaiming a worktree a bare shell holds.

**`housekeeping.sh` asks about agents, not processes.** `keep:in-use` means an agent
stands there. A bare shell with no agent no longer holds a tree hostage; the tree is
judged by the ordinary verdicts, `keep:dirty` and `keep:unpushed` are still never
touched, and an unreadable agent list falls back to the old answer (`keep:in-use`)
because assuming a seat is dead is the irreversible direction.

**Seated by install and update, mended for old homes.** `bin/engine/ymir-install.sh`
gains a `seats` step (and NAMES the faults under `--check`); `bin/agents/groa-update.sh`
re-seats the sweep after every update and reports it under `--check`;
`bin/agents/eir-doctor.sh` has a `seats` surface whose fix mode calls the migration.
`.agents/migrations/0019-a-worktree-is-not-a-root.sh` heals homes installed earlier:
it prunes linked-worktree paths from `~/.pi/agent/extensions/.ymir-root` (backup kept)
and switches affected Eindri worktrees to the sparse-checkout exclusion.

**A worktree is not a root, in the engine too.** `src/ymir_runtime/seat.py` names the
MAIN tree's `.pi/extensions` to `bin/seat/pi-launcher.sh` when `roots.root` is itself a
worktree (`git rev-parse --path-format=absolute --git-common-dir`), because a worktree has
no extension tree of its own by design and the generator refuses a seat that names one.

**A worktree is not a root.** `valknut-load.sh` refuses to record a linked worktree in
`.ymir-root` (the one test: `git rev-parse --git-common-dir` differs from `--git-dir`),
and prunes any an older seat recorded. `einherjar-spawn.sh` excludes `.pi/extensions`
by that same sparse-checkout rule instead of `rm -rf` + `--assume-unchanged`, which was
a per-FILE bit that left 45 deletions in every worker's `git status`.

## The audit says it in one line, and the reaper reads every tab (2026-11-14, plan 293)

The fault this answers: `--sweep` walked only the workspaces the SPAWNER raises, so a
worker seated **by hand** — a tab in the helm's own workspace — was invisible to it. On
2026-11-14 one machine carried 36 agent panes and the reaper could see none of them; the
helm retired them with a shell loop pasted into a pane, and that loop died with the pane.
A measurement that lives in a pane is not a capability.

**`bin/seat/seat-audit.sh` is the measurement, shipped.** One line per agent pane in every
workspace and tab, for the runbook's four checks (`hodd/docs/runbooks/retiring-finished-agents.md`):

```
seat-audit.sh                 # TOON: pane, status, agent, folder, branch, dirty,
                              #       unpushed, in_main, pr, mergeable, verdict
seat-audit.sh --tsv           # the machine face: + tab, workspace, focused, why, report
seat-audit.sh --pane <id>     # one pane
seat-audit.sh --no-pr         # never ask GitHub (offline, or a planted answer)
seat-audit.sh --fetch         # fetch origin first: a truthful unpushed count
```

**The verdicts are the runbook's table, in one place** — `working`, `dirty`, `unpushed`,
`landed` (in `origin/main`, or a PR the service says `MERGED`), `open-pr` /
`open-pr-conflict`, `pr-closed`, `recon-with-report` (its own report, never a sweep stub), `recon-no-report`, `unmerged`,
`no-origin-main`, and the two that keep a live worker's seat (#1274): `errand-open` (the errand record has no terminal
word) and `resting` (the harness spoke within the 30-minute idle grace). `bin/seat/seat-reap.sh` acts on that word and never re-decides it.

**Two measurements are deliberately not taken here.**

- `git merge-tree` is never called: it hung for 30 s with no CPU use on this repository.
  Mergeability is asked of GitHub (`--json mergeable`), the only side that knows, with ONE
  `gh pr list --limit 1000` per repository. A batch that returns fewer rows than the limit
  is COMPLETE, so a branch missing from it has no PR — a fact, and no second question.
  It is asked only about a pane that COULD close (clean, pushed, not working): a dirty
  or unpushed seat is refused before its PR matters, and the call is paid at every
  session start.
- No `git fetch` per pane: the sweep runs at every session start. Without a fetch
  `origin/<branch>` can only understate what the remote holds, so a stale read refuses to
  close a seat rather than closing one early. `--fetch` takes the truthful count.

**The three skips are refusals, not omissions**: the caller's own pane (`HERDR_PANE_ID`),
any repository's own checkout (a seat, not an errand — skipped by SHAPE, not by branch
name), and a folder that is not a git repository is a `no-git` ROW rather than a silence.

**`--sweep` now reads the whole hall.** After the `eindri-*` stage it asks `seat-audit.sh`
once and closes a hand-seated seat only when the verdict is `landed` or
`recon-with-report` — never `working`, `dirty` or `unpushed`. It closes the WORKSPACE when
the seat owns one (the `eindri-*` shape, so no empty workspace is left behind) and the
TAB otherwise, and it never closes a pane herdr reports as `focused`: that is where the
operator's hand is. `SEAT_REAP_TABS=0` turns the stage off. Each close is written as one
dated line to the report the runbook names, `state/eindri-reports/<helm>.md` — the helm's
name read from the lease, `SEAT_REAP_REPORT` overriding it.

**Nothing is deleted.** No branch and no worktree is removed by either door; a merged
worktree is `bin/forge/housekeeping.sh`'s judgement, made only after its branch is merged
and no shell stands in it.

## Approved models — the allow-list at every spawn door (2026-11-12)

A worker may run only on a model the operator's allow-list allows. The list is the
operator's own file in the home, `<home>/config/models-allowed.yaml`; the tree ships only
`config/models-allowed.yaml.example`. The rule has one home, `src/ymir_runtime/allow.py`,
and one shell door, `bin/model/model-allow.sh`.

| Door | Where it asks |
|---|---|
| `bin/agents/einherjar-spawn.sh` | after harness and model resolution, before the engine hand-off and the worktree; a raw launch's `--model` too |
| `src/ymir_runtime/seat.py` | after `harness.resolve`, before `worktree.ensure`; a refusal is an `EngineError` (exit 1), never the exit-4 hinge |
| `bin/seat/herdr-run.sh`, `bin/agents/agent-run.sh` | before the pane or the harness runs |
| `bin/model/model-resolve.sh`, `bin/model/agent-model.sh` | every resolution carries the verdict; `agent-model` picks only from allowed rows |
| `bin/agents/eir-doctor.sh` | surface `models`: live seats, `agents.yaml` rows and pi's default |

The Claude harness never takes another harness's model. With no `--model` it gets the list's
`defaults.claude`, and a family alias such as `opus` resolves to the allowed id. A grant
(model, reason, granted-by, granted-at, expires, optional `uses`) allows one model on purpose.
Its uses are counted per errand in `<state>/model-allow.log`. No environment variable allows a
model. A list that does not parse fails closed. No list at all is `unpoliced`, which Eir reports.

## No helm, no errand — and the helm runs the pin (2026-11-12, plan 257)

**The seat gate.** `seat()` in `src/ymir_runtime/seat.py` refuses before anything is
created when no live helm holds the arm lease. The lease must exist, its `state=` must be
this house (compared by real path, so `<tree>/state → <home>/state` is one house), its pid
must be alive with its recorded `/proc` start time, and its heartbeat must be inside
`BROKK_WATCH_HEARTBEAT_STALE_SECONDS` (60). The refusal is `NoHelm` (exit **1**), never
`EngineRefusal` (exit 4): on 4 the shell door runs its old road and would seat the worker
anyway. `YMIR_DISPATCH_NO_HELM=1` is the loud override and lands in the meta as
`helm_bypass=`.

**One shelf.** The lease is the authority for the errand's record root: the meta, status
and brief go to the lease's `state=`, never to a seat's private `BROKK_STATE_OVERRIDE`.
The lease is looked for on `roots.state` and then on the arm shelf (`$YMIR_STATE_DIR` →
`<home>/state`). The meta records `helm_pid`, `helm_gen` and `helm_state`.

**The record is the wake.** `watch.terminal_status_wake` raises one `signal: <id> <line>`
for a `done:`/`failed:`/`needs-decision:`/`paused:` line newer than `state/<id>.woke`.
`.arm.terminal-epoch` seeds older lines silently. `eindri-acclaim.sh` writes the same
cursor, so the loud road and the record never wake twice.

**The pin.** `bin/pi/arm-pin-lib.sh` is the one resolver (`YMIR_RUNTIME_DIR`,
`YMIR_RUNTIME_BRANCH` from `runtime.env`). `syn-watch-arm.sh` hands over to the pin's
client (`YMIR_ARM_PINNED=1` stops a loop; `YMIR_ARM_TREE=1` is the override), and the pi,
OpenCode and Claude adapters call the pin's client. The daemon writes `pin=` and
`pin_behind=` into the lease. Gróa fast-forwards the pin (a `pin` row) and runs
`runtime-deploy.sh` when it moved. Rödd's `start.sh` and `src/main.js` run the pin.
`bin/pi/arm-pin.sh status|check` puts the age on the board; Eir's surface is `armpin`.
Fix note `docs/fixes/agents/2026-11-11-no-helm-no-errand.md`.

## The helm knows itself — the lease carries who, what for, where and which pin (plans 254 B1b/B1c · 257 H7/H8 · 254 B7)

Appended 2026-11-12. The lease format in the state table above (`pid starttime gen mode session heartbeat
state`) stands as the record of what it was; this section is what it now carries.

The arm writes these fields at take, beside the old ones and the `role=` of plan 254 phase 1.

| Field | Value | Where it comes from |
|---|---|---|
| `seat=` | the name this seat answers as, else `unnamed` | `~/.pi/agent/extensions/.ymir-seat` `primary=` — never invented (Rule 44) |
| `charter=` | `planning,mail,the-work-in-hand,dispatch-on` | the Allfather's own definition of the helm's work |
| `host=` / `machine=` | this machine, and its key in the seat registry | `.ymir-seat` `host=`, else `hostname` · `hodd/identity/seats.yaml` |
| `fleetrole=` | heart · forge · dev · hand | `bin/fleet/role.sh resolve` (or `YMIR_ROLE`) |
| `fleet=` | the fleet's name, as one token | `seats.yaml` `fleet.name` |
| `pin=` / `pin_behind=` | the pinned runtime's sha and `git rev-list --count HEAD..origin/main` | `YMIR_RUNTIME_DIR`, else `$YMIR_HOME/config/runtime.env` |
| `identity=` / `missing=` | `held`, or `readonly` with the field named | derived at take |

The resolver is `src/ymir_runtime/identity.py`, cached for five minutes so the poll loop does not pay
two git calls a beat. `bin/engine/ymir-engine.sh identity [--check]` prints it; `--check` exits 3 and
names the field when host or fleet role cannot be resolved.

**One row reads it back.** `bin/seat/helm-identity.sh` owns the row, so `bin/voice/rodd-arm.sh who`,
`bin/seat/lock-ask.sh who` and the Sága digest (`--line`) cannot print three different answers.

**The holder gate.** A claimant whose machine cannot resolve its host or fleet role does not take the
helm: `rodd-arm.sh hold` refuses with exit 3, and `bin/pi/syn-watch-arm.sh` refuses with *clause 4*,
each naming the missing field. The standing arm service still beats, but writes `identity=readonly`.

**Rödd runs the pin.** `apps/rodd/start.sh` resolves the pin and hands over to `<pin>/apps/rodd/start.sh`
when launched from anywhere else; an absent pin is one named line and no Rödd. Her Electron entry resolves
the face and the tool server's `--app-dir` through `apps/rodd/src/pin.js`. Her unit template
`apps/rodd/electron/ymir-rodd.service.in` is rendered by `bin/desktop/desktop-place.sh` with
`ExecStart=<pin>/apps/rodd/start.sh`, so `runtime-pinned-guard.sh` judges her like every other unit.

**The armpin surface.** `bin/seat/armpin.sh` fails when the pin is behind `origin/main`, or when a
supervisor — the arm service (judged by its `PYTHONPATH`), an arm client, Rödd's window or her
`uvicorn --app-dir` — executes from outside the pin. Eir reports it as `armpin`; the mend is
`bin/engine/runtime-deploy.sh`.

**A refusal is keyed (B7).** `bin/voice/rodd-helm.sh` sends every refusal through
`bin/notify/send.sh --key rodd:refusal:<sha of the instruction>`; the instruction is hashed without its
timestamp, so the same request is one toast per window and always one room line. Her own notices that
return as wakes are heard, never judged again. `bin/voice/voice-toolbox.py` serves any memory item that
asks her to merge with `void` and the reason (Rule 08).

## The record doors on every seat (plan 405, 2026-12-10)

`bin/fleet/fleet-ensure.sh` keeps the heart's record doors (well, cards, skills, tickets, meetings) reachable and
says when they are not. Three verbs, each also run by `ensure` and reported by `status`:

| Verb | What it does |
|---|---|
| `doors [--fix]` | On a heart: publishes each door on the tailnet, `tailscale serve --bg --tcp <p> tcp://127.0.0.1:<p>`. Never funnel, never a wide bind. Ports from the gateway's knobs, or `YMIR_HEART_TAILNET_DOORS`. A clean skip with the remedy when tailscale is absent or lacks operator rights. `YMIR_HEART_TAILNET_SERVE=0` publishes nothing. |
| `stale [--fix]` | Names an owned unit whose ExecStart path no longer exists (STALE). `--fix` re-renders it, resets the failure and restarts it. |
| `wire [--check]` | Puts pi's record MCPs (`mcp-adapter.json` and `mcp.json`) on one road: `YMIR_RECORD_ROAD=heart` (the heart's tailnet doors, from the registry), `gateway` (this seat's `:8316`), or `auto` (heart whenever the registry names the heart's tailnet address, the heart included: one road for every seat). On the heart road a write fails while the heart is dark; the seat reads locally and writes nothing. The ssh forward (`bin/bridge/heart-doors.sh`) is raised only on the gateway road. |

The published doors carry no credential; the tailnet's ACL is their wall, and the ward does not yet read
`tailscale serve status`. That gap is open for the Allfather.

**The seat's currency.** `bin/time/seat-currency.sh` compares the seat's main checkout and its home with their
upstreams after one bounded fetch, and never pulls. The Sága head prints its `--head` lines under NEEDS THE ALLFATHER
when a tree is behind or diverged, and is silent when both are current. `plan.sh new` already refuses on a home that
is behind (Rule 45).

**A worktree on any road.** `bin/seat/herdr-run.sh`'s re-attach road seals the worktree it makes with
`bin/seat/valknut-load.sh --seal`, so it carries no second extension home.

## CHANGE LOG

- **2026-11-08** — Appended with the capability: the canon, the estate door, the widening of `domain.sh`,
  the tree ward, the kit shelf and its two gates, the card, and the first two estates measured (Ymir 6 held
  · 12 unheld; the client's estate 4 held · 14 unheld, its tenancy ground refused by name at the gate).
  Plan 219; fix note `docs/fixes/collab/2026-11-08-the-kit-carries-the-inventory.md`.
- **2026-11-08** — Appended with the capability: the release model (build · health · flip), the shared
  shelf, the one-rename law with its forbidden form, the automatic rollback inside the watch window, the
  retention rule, and the `--root` contract that lets a release be proved by its own scripts. Plan 221
  P0–P2; fix note `docs/fixes/runtime/1.0.5-the-apps-run-from-a-release-behind-one-symlink.md`.
- update-loop: bin/engine/update-loop.sh
- **2026-11-10** — Appended with the capability: the seat sweep (`bin/seat/seat-reap.sh`), the
  recorded workspace id, the agent-aware housekeeping verdict, the worktree-is-not-a-root rule,
  migration 0019 and the install/update/Eir wiring. Fix note
  `docs/fixes/agents/2026-11-10-the-arm-closes-finished-seats.md`.
- **2026-11-12** — Appended with the capability: the model allow-list and its grants
  (`bin/model/model-allow.sh`, `src/ymir_runtime/allow.py`), enforced at the spawner, the engine,
  herdr-run, agent-run, the resolver and agent-model; Claude defaults to its own allowed model; Eir's
  `models` surface. Fix note `docs/fixes/model/2026-11-12-only-approved-models-spawn.md`.
- **2026-11-12** — Appended with plan 257 (H1–H3, H6–H8): the seat's helm gate as a hard
  refusal, the lease as the record root, the record-as-wake cursor, the pinned arm client and
  adapters, Gróa carrying the pin, Rödd on the pin, and `armpin`. Fix note
  `docs/fixes/agents/2026-11-11-no-helm-no-errand.md`.
- **2026-11-12** — Appended with the capability: the helm's identity in the lease (seat · charter ·
  host · machine · fleetrole · fleet · pin · pin_behind), the one-row reader, the holder gate (clause 4),
  Rödd on the pin with her unit template, the `armpin` surface, and the keyed refusal. Plans 254 and 257;
  fix note `docs/fixes/runtime/2026-11-11-the-helm-knows-itself.md`.
- **2026-12-10** — an Eindri smith on plan 405, for the Allfather. New section *The record doors on every seat*:
  `fleet-ensure.sh doors`, `stale` and `wire` (one record road, `YMIR_RECORD_ROAD`), `seat-currency.sh` in the Sága
  head, herdr-run's re-attach road sealing its worktree. Fix notes under `docs/fixes/fleet/` and `docs/fixes/seat/`,
  dated 2026-12-10.


*Appended 2026-11-12 (plan 262):* main's one OpenCode door, `bin/seat/opencode-launcher.sh`, prints `env OPENCODE_CONFIG_CONTENT=… opencode run [--model M] --auto "<brief>"` (OpenCode v2's interactive screen refuses `--model`). The herdr road runs that line with `hdr pane run` and counts the seat only once `seat-prove.sh` finds the agent; an explicit `--kind` wins over `agents.yaml`; the tmux fallback runs the same line; an exact `provider/model` is verified with `opencode-launcher.sh has` (OpenCode's own list, because pi's catalog lacks the `opencode/` provider). Guards: `bin/gates/tests/test_opencode_launcher.sh` and Eir's `opencode` surface. Fix note `docs/fixes/agents/2026-11-12-an-opencode-worker-actually-starts.md`.
- **2026-12-14** — an Eindri (errand rework-1177-08ec079), PR #1177 rework item 2. §11: added
  `BROKK_PI_ARM_SLOW_TIMEOUT_MS`. Source: PR #1177.
- **2026-12-28** — an Eindri (errand saga-head-budget; rework-1322-ff4e021), for the Allfather. The Sága
  reference now names the 2-line well cap and the 3-decision cap the head asks for (the daily digest still carries
  the top five). Was: "the well keeps at most three lines in the head" and `decision.sh head 5`. Why: align with
  the 2026-12-28 head caps that keep a busy head inside its 60-line / 8 KiB budget. Source: PR #1322; fix note
  `docs/fixes/agents/2026-12-28-the-galdr-reference-names-the-new-head-caps.md`.

## The pinned runtime — what restarts, and who writes the units (plan 269, 2026-11-12)

`bin/engine/runtime-deploy.sh` moves `~/ymir-runtime` to origin/main, installs its dependencies, and then restarts
**the units the register owes this seat** (`bin/engine/units.sh list --restart`, from `config/units.yaml`) — timers
included. It no longer works from a fixed list of ten; `YMIR_RUNTIME_UNITS` in `runtime.env` is an override only.
Before the restart it runs `units.sh write --no-restart` from the pin, so a unit that runs a working tree is
rewritten onto the pin and its old line logged. `--no-restart` fetches, moves and installs dependencies and stops;
`runtime-seat.sh` uses it.

A seat with no pin is seated, not skipped: the installer step `runtime` and Gróa both run
`bin/engine/runtime-seat.sh`, which clones the pin from origin/main and records it in `<home>/config/runtime.env`.
Gróa also runs `units.sh write` after every update, so a unit seated from a worktree is caught within a day.
Eir's `runtimepin` surface runs `units.sh check` and its mend is the seat door. The resolver default
(`~/ymir-runtime`, applied once the checkout is seated) lives once in `src/ymir_runtime/paths.py` and
`bin/pi/arm-pin-lib.sh`.

## Bearings in every brief, and the project's own folder (plan 291 parts 2 and 3, 2026-11-14)

At the Allfather's word — *"we need to update the endri system so they are allways using and updateing this when
getting send out"* and *"when we sending workers for diffrent projects the need to be send from the project foldeers
they are going to work in so they dont do the updates in ymirs repos"* — two things moved from the helm's habit into
the system.

**Bearings.** `bin/agents/eindri-bearings.sh <path|id|alias>` prints one generated Markdown section with three parts:
(a) the fixed core — the shipped, agnostic `.agents/assets/agents/eindri-core.md` followed by the home's overlay
`$YMIR_HOME/config/eindri-core.md` (this fleet's names, panes, machines and standing words live only in the overlay);
(b) the project's records — the row's `records:` block (`in_repo` · `in_home` · `boards` · `merges`) through
`bin/agents/project-target.sh records`, each with the duty *read before you write, update before your report*, and a
project with no block gets a plain statement plus the registry row to add, never an invented path; (c) the home's
document map — `.ymir-layout.yaml` shelves, `hodd/docs/INDEX.md`, the home's own map (`hodd/`), the plan-ledger READMEs and
`state/eindri-reports/`. `eindri-start.sh` prepends it to the request on both roads and for every harness, and the
engine prepends it in `seat._prompt_for` for an errand seated through `einherjar-spawn.sh`; both skip it when the brief
already carries the marker `<!-- eindri-bearings:v1 … -->`, so a brief is never doubled. `--marker` prints that marker,
`--check` says whether every door the section reads answers.

**The project's own folder.** `bin/agents/project-target.sh resolve|records|worktree` is the ONE resolver: a path, an
id or an alias resolves through `hodd/identity/projects.yaml` to *this machine's* clone (`clones.<host>`, then
`local_clone`, then the row's `repo`), and `kind` is `ymir` only for the tree the door lives in. `eindri-start.sh
--project` now passes that token through it; when the kind is `other` it makes the worktree **in that repository** by
the row's own `worktree: {command, path, branch}` (each with `{id}`; default `git worktree add -b eindri/<id>
<clone>/.yggdrasil/<id>`), cds there, and passes `--main` to `herdr-run.sh` so no second worktree is nested. A row with
no clone on this machine is refused with the row named. `--dry-run` prints the seat plan (project, clone, worktree,
branch, seat folder, harness, model, bearings carried) and seats nothing. The engine never owns an errand for another
project. `registry/projects.yaml.example` documents both blocks and `.agents/skills/jord-projects/SKILL.md` says
`project add` asks for them.

**The packet carries it.** `bin/forge/handoff-packet.py write` gained `--record "<path>|<what>"` (or
`--record "none|<why>"`); `check` refuses a packet with no `records[]`, an empty one, or a `none` with no weighable
reason, and `schemas/handoff-packet.toon` documents the block as rule 7. `bin/agents/erindi-brief.sh` tells every
worker to write the same line in its report.

Guards: `bin/agents/tests/test_eindri_bearings.sh` (17) and `bin/agents/tests/test_project_target.sh` (20) on planted
homes and repositories, and `bin/gates/tests/test_handoff_packet.sh` (20, four new records cases). Fix note
`docs/fixes/agents/2026-11-14-bearings-in-every-brief.md`.

**The launcher waits for the agent (plan 291 row 5).** `herdr agent start` returns when the pane holds an
agent, not when the harness can take input — measured 2026-11-14, two hand-seated workers sat idle until their
prompt was sent again. `bin/seat/agent-state-lib.sh` is the one reader of herdr's own `interactive_ready` and
`agent_status`; `bin/seat/herdr-run.sh` waits for readiness (bounded, 20 s), speaks, confirms the agent moved
(`working`/`done`) and retries the prompt once if it did not. `idle` + `interactive_ready: false` is not ready;
`working`/`done` are past needing input; a blind reader answers `unknown`, never `ready`. The runbook is
`docs/runbooks/send-an-eindri.md`; the guard is `bin/seat/tests/test_agent_state.sh` (9 cases against a stub
herdr).

## The wardens belong to one named machine (plan 290 §3, 2026-11-14)

A register entry is a **capability**, never a decision to act outward. Until 2026-11-14 the two were the
same thing: `config/units.yaml` carried `roles: [heart, forge, dev]`, so a machine merely having a role was
seated a merging warden — and a merging warden from a collaborator's own install merged pull requests in this
repository under a GitHub account this fleet does not own.

```
wardens[6]{piece,what,where}
  "the file","this machine's own decision, one per machine, read by this machine alone","$YMIR_HOME/config/machines/<machine>/wardens.yaml"
  "the reader","one parser, one precedence rule: door key > machine-wide default > door default","bin/forge/warden-policy.py"
  "the library","the gate every outward door sources: on, own-repo, identity, merge, Rune","bin/forge/warden-lib.sh"
  "the seater","asks the reader (`seat-plan`) before writing a unit; `not-seated` otherwise","bin/engine/units.py"
  "the template","every door off, `merge: off`","`.agents/config/machine-wardens.example.yaml`"
  "the migration","records what a machine does today as `enabled: on`; starts and stops nothing",".agents/migrations/0023-wardens-per-machine.sh"
```

The key is **`enabled: on|off`**, never a bare `on:` key: YAML 1.1 reads the key `on` as the boolean `true`,
so `on: on` loads as `{True: True}` and every reader sees no policy at all. An absent `enabled` is **off** —
that is what makes a fresh install, a collaborator's or a stranger's, seat nothing outward.

**An existing installation is treated like a new one** (migration `0024-wardens-off-until-named`, run by
`bin/engine/ymir-migrate.sh apply` — which the installer and Gróa both call): every outward door is turned
off, the timer the old install seated is stopped and disabled (its unit file is kept), and `was_on: <date>`
records what it was running so the operator can turn back on what he owns. `bin/engine/units.py` does the
same on every later write (`retire_unit`), so a door that is off never keeps a live clock.

The five rules a door keeps, in the order the library asks them: is this door named ON here; is every
`owner/repo` in the operator's registry (`hodd/identity/projects.yaml`); does `gh api user` answer as the
identity the machine names for that duty (a mismatch is a refusal that prints both names); and — for a merge —
`merge: on` **and** the fleet registry naming this machine heart **and** `bin/forge/merge-verdict.sh` saying
yes. Every outward act is one Rune carrying machine, door, identity, repositories and the verdict.

Gated doors: `queue-warden`, `review-watch`, `review-seat`, `review-loop` (`review-shelf.sh tick`), `pr-watch`,
`issue-watch`, `ship-watch`, and the outward Nornir jobs `gna-mail`, `snotra-mail`, `git-sync` (push only),
`private-scan`. `gather`, `ship` and `mjollnir` are a hand's doors: never seated, so never held off, but still
gated by repository, identity and record. The proof is `bin/gates/tests/test_warden_lib.sh`, run by CI as the
`wardens-own-only` gate; the how-to is `docs/features/wardens-per-machine.md`.


## 2026-11-14 — a release builds the smithy's eye, and the release proof says whether it did

`bin/engine/release.sh` (`build` / `prove` / `flip` / `rollback` / `status`) supersedes the
`release-build.sh` + `release-flip.sh` pair described above; the layout and the one-atomic-rename flip
are unchanged, and the door now proves a release from the inside before it earns `.release-proved`.

**The fault this section records.** The Smíðja visualizer is a NESTED app
(`apps/smidja-factory/apps/visualizer`) with its own `bun.lock`, so the root `npm ci` never installs it
and `release.sh build` never built it. A release therefore served `:8437` with no interface at all,
while the tree kept a **committed** `dist/` — so a checkout served a bundle and a release could not,
and no gate compared the two. The bundle left git on 2026-11-14 (plan 288 step 7, plan 287 P4), which
is what made the hole visible.

```
release_build[4]{step,what,why}:
  "the nested app","bun install --frozen-lockfile && bunx vite build in apps/smidja-factory/apps/visualizer","its own lockfile: no root install reaches it; a failure stops the release (exit 19)"
  "no bun","one SKIP line, never a green","a machine without bun serves the smithy's API with no UI, and says so"
  "the proof row","visualizer: ok | FAIL (bun present, no dist) | skip (no bun)","the row count in the TOON header is computed, never hardcoded"
  "the guard","a checkout already carrying a stale dist/ cannot prove a release wrong","that is why the bundle is no longer tracked"
```

The doors that build this bundle are three and all pre-date the removal: this one,
`bin/desktop/app-build.sh` (the npm prepack, whose `files` allowlist names `…/dist/**`) and the
install's `step_smidja`. Fix note: `docs/fixes/engine/2026-11-14-a-release-builds-the-smithys-eye.md`.
## What never landed, and the batch that waits (plan 293 parts 3–4, 2026-11-14)

Two gaps the audit of 36 agent panes exposed, both now closed in code rather than in a runbook.

**The digest gained a `== LANDING ==` section.** `bin/time/saga-session-start.sh` runs
`bin/time/saga-land-warnings.sh`, which answers two questions and prints one `landing[]` block:

- a worker branch (`eindri/*`, `agent/*`, `claude/*`) pushed to the remote, older than
  `SAGA_LAND_MIN_AGE_HOURS` (default 4), carrying no pull request or one closed without a merge —
  named with its age and with the `bin/forge/gather.sh <id>` that would land it;
- commits that exist on no remote, on any local branch including `main` — counted once, with the
  branches that hold them.

It is read-only: nothing is fetched, pushed or written. It reads `refs/remotes/<remote>` as they
stand, takes already-merged branches from one `for-each-ref --merged` read, and asks `gh` once with a
deadline for every branch's PR state. Offline it prints `PR state unread` and never claims a branch
has no PR — a question nobody answered is not evidence. A checkout with no `origin` or no base branch
says so instead of reporting a clean hall.

**The last errand of a batch prompts the gather.** `bin/forge/gather-notice.sh <id>` is asked by both
roads that see an errand reach a terminal word: the arm's close (`bin/agents/eindri-dispatch.sh
close`) and the worker's terminal act (`bin/agents/eindri-acclaim.sh`). If that errand was the last
unfinished member of its batch it queues ONE wake line —
`batch <wave> is finished — gather it: bin/forge/gather.sh <ids…>` — once per batch, with the house
and fleet read from the home's registry at run time. Membership is the record the dispatch already
keeps (`mode=batch` and the same `wave` in `state/<id>.meta`); an errand already shipped is never
named twice, and a batch that is finished with nothing gatherable prompts nothing.

Guards: `bin/time/tests/test_saga_land_warnings.sh` and `bin/forge/tests/test_gather_notice.sh`, run
by CI as the `landing` and `gather-notice` gates. Fix notes
`docs/fixes/time/2026-11-14-the-digest-sees-what-never-landed.md` and
`docs/fixes/forge/2026-11-14-the-last-errand-calls-the-gather.md`.

*A correction, appended the same day (plan 293 part 3).* The first run named four branches "pushed, no PR,
not merged" while they were riding inside open **gathered batch** pull requests — the batch road merges
each errand's branch into one batch branch, so an errand's own head carries no PR. The door now takes the
open PR heads from the one `gh` answer it already has, computes their reachable commits in **one**
`git rev-list`, and asks `git for-each-ref --contains` only of a branch that proves carried. Such a row is
its own kind, `in-pr`: `eindri/x — 5h: in batch PR #750, not merged yet`, action *nothing to gather*.
Cost on this tree: 12 s → 3.9 s (the first version asked one `--merged` read per open PR). Fix note
`docs/fixes/time/2026-11-14-a-branch-inside-a-batch-pr-is-not-waiting.md`.

## The ready check — one vocabulary for both backends (plan 303 §12.3 step 1, 2026-11-16)

A relay that wakes an agent must first know whether the agent can take a turn. Until
2026-11-16 nothing answered that for both backends, and a pane standing on a harness
dialog swallowed the first line typed into it with no error anywhere.

`bin/seat/agent-ready.sh` (over `bin/seat/agent-ready.py`) is that answer, in four
words, for herdr panes and Hermes sessions alike:

```
ready_check[4]{answer,means,exit}
  "ready","the target can take a turn now","0"
  "working","mid-turn; a message queues behind it","1"
  "blocked: <why>","it exists and cannot take a turn — the reason is what a person acts on","2"
  "dead","the target is not there","3"
```

- **herdr**: `agent get` for the state, `agent explain` for the reason. `blocked` is
  classified from herdr's own evidence text — the folder-trust signature is
  `blocked: trust prompt`, any other dialog is named by its rule
  (`blocked: prompt (permission)`). `idle` with `interactive_ready: false` is
  `blocked: not at an input prompt`, never ready (the launch fault of plan 291 row 5).
- **Hermes**: `hermes sessions list` is the directory; the runtime's own
  `session_admissions` table, read `mode=ro` by the last admission, is the state.
  `unknown` → `blocked: lost turn, run recover`; `queued`/`started` → `working`; a
  settled session → ready, because `hermes chat --resume` still takes a turn.
- **Targets**: bare `<pane>` or `herdr:<pane>`; `hermes:<id-prefix-or-title>`. A bare
  target is herdr, so nothing that already works changes shape. `--all` enumerates
  both backends; `--json` gives `{target, backend, state, word}`. Several targets exit
  with the worst answer.
- `HERMES_HOME` and `AGENT_READY_HERMES_DB` point the store elsewhere, which is how the
  test judges the reader against a fixture of the runtime's own table instead of a mock
  invented for it.

Guard: `bin/seat/tests/test_agent_ready.sh` (19 cases, stub `herdr` and stub `hermes` on
`PATH`, `HOME` and the store under a temporary directory). The door that wakes a target
is step 4; the directory that lists the fleet is step 2. Fix note
`docs/fixes/agents/2026-11-16-the-ready-check-speaks-one-vocabulary.md`, how-to
`docs/features/agent-ready-check.md`.

## The directory is herdr, and a dark machine is a row (plan 303 §12.3 step 2, 2026-11-16)

Discovery used to be opt-in: an agent existed to a peer only after somebody ran an
announce command by hand, and the one peer that had been announced outlived its agent.
`bin/bridge/ratatoskr.sh who` (over `bin/bridge/ratatoskr-who.py`) reads what is alive
instead.

```
who_contract[5]{piece,rule}
  "the source","`herdr agent list` on this machine first, then on every machine `hodd/data/fleet.json` names"
  "the road","each far machine is asked once, in parallel, over its own ssh road; the arm holder is resolved there by `bin/agents/eindri-notify.sh --status`, never by a second copy of that logic"
  "the state","the same four words `bin/seat/agent-ready.sh` answers with — this machine's reason from `herdr agent explain`, a far machine's `blocked: dialog`"
  "a dark machine","a ROW that names the road that failed, never silence: 'no agents there' and 'nobody could ask' are different claims"
  "the arm","`yes` on the holder's pane; when that pane holds no agent herdr lists, a row of its own says so"
```

`herdr agent list` JSON is read from stdout **or** stderr: herdr answers a present agent
on stdout and a missing one on stderr with exit 1. A reader that watches one stream calls
every empty pane "unsure".

Flags: `--local`, `--machine NAME`, `--no-arm`, `--json`. Guard:
`bin/bridge/tests/test_ratatoskr_who.sh` (15 cases, stub `herdr` and stub `ssh`, fixture
fleet registry). Fix note `docs/fixes/bridge/2026-11-16-the-directory-is-herdr.md`,
how-to `docs/features/ratatoskr-who.md`.

## One queue, and the claim is a rename (plan 303 §12.3 step 3, 2026-11-16)

The house had four mailboxes in four formats (Sága's wake queue, the hall's `todo`, the
a2abridge inbox, Ratatoskr's tasks), so an agent never knew where to look. There is one
format now, at `$YMIR_HOME/state/ratatoskr` (override `RATATOSKR_QUEUE`):

```
queue[3]{shelf,written_by,meaning}
  "inbox/","the sender","HANDED — not delivered"
  "claimed/","the receiver, by RENAMING the file","the rename is atomic: one receiver wins, the loser is told which shelf holds it"
  "done/","the receiver's reply","DELIVERED — the reply is in the same file that carried the question"
```

Doors: `bin/bridge/ratatoskr.sh send|inbox|claim|reply|show|count` over
`bin/bridge/ratatoskr-queue.py`. A task file is `id/from/to/created/state/claimed_by/
claimed_at/answered_at` between `---` fences, then the text, then `## reply`. An address
matches in all three spellings a pane has, so `--for w1:p2` finds a task sent to
`herdr:w1:p2` or `host-a/w1:p2`.

The queue is private state, so it lives in the home; the tree carries the door only. Guard:
`bin/bridge/tests/test_ratatoskr_queue.sh` (23 cases, a temporary queue directory; the two
claims race and the second is refused). Fix note
`docs/fixes/bridge/2026-11-16-one-queue-and-the-claim-is-a-rename.md`, how-to
`docs/features/ratatoskr-queue.md`.

## The relay — wake, confirm, retry once, return (plan 303 §12.3 step 4, 2026-11-16)

A task on a shelf is not a conversation. `bin/bridge/ratatoskr-relay.sh` (over
`bin/bridge/ratatoskr-relay.py`) is the loop, one process per PERSON, never per agent:

```
relay_rules[5]{rule,why}
  "only a ready target is woken","a blocked pane swallows the line (blocked_prompt), a mid-turn agent queues it, a bare shell loses it"
  "two wake verbs, probed","`herdr agent prompt` on 0.9.1; `agent send` + `pane send-keys Enter` on 0.7.4 — probed from BOTH help shapes, never a version table"
  "confirm, then retry once, then say so","claimed or answered = the wake worked; still on the shelf and the agent idle = one retry; then `miss: <id> <pane> <why>` in relay/misses.log"
  "the answer returns to the ASKER's pane","`[ratatoskr · from <claimer> · re <id>] <reply>`, once, and only when the asker is ready; a far machine is `owed` to the edge"
  "no agent runs unowned","the unit runs `--require-arm`: with no live arm holder it WAITS and logs once, rather than serving a machine nobody supervises (RULES/55)"
```

**Three faults the live proof found.** (1) pi reports `done` when a turn has finished, and
`agent-ready.sh` read `done` as `working`, so every finished pi agent looked busy for ever —
`done` is `ready`. (2) A wake whose text carried newlines was accepted by herdr
(`agent_prompted`) and never reached the session; the wake is one line. (3) A wake stamped
`from an agent` is refused by a disciplined agent as data-not-an-order (RULES/39), so the
wake is stamped as the house's relay service. (4) The verb probe could see only one of
herdr's two help shapes, so the relay took `agent send` on a herdr without it, typed
nothing, and reported a wake: both shapes are read now and a refused `send` is a failure.

**Arrival.** `config/units.yaml` carries `ratatoskr-relay`; `bin/engine/ymir-install.sh`
step `a2a` seats it with `bin/engine/units.sh write ratatoskr-relay`, so a fresh install and
every update have the loop. Guard: `bin/bridge/tests/test_ratatoskr_relay.sh` (19 cases,
stub `herdr`, temporary queue). Fix note
`docs/fixes/bridge/2026-11-16-the-relay-wakes-and-returns.md`, how-to
`docs/features/ratatoskr-relay.md`.

## The arm door — a task for a machine, or a refusal by name (plan 303 §12.3 step 5, 2026-11-16)

The relay wakes a PANE. A task addressed to a MACHINE has no pane: what answers for a machine
is its one live arm holder, which is a session holding the lock, not something herdr can be
told to prompt. `bin/bridge/ratatoskr-arm.sh <machine> "<one line>"` is the one door:

```
arm_door[4]{rule,why}
  "the registry decides what a machine is","a name the fleet registry does not hold is refused by name and nothing is handed"
  "here, eindri-notify.sh","resolves the lock owner's pane and speaks into it; no live holder is REFUSED, exit 1"
  "there, arm-send.sh","carries the line over that machine's own road and keeps the far door's own words, including `nobody holds the arm on <machine>`"
  "handed, never delivered","the task counts only when the holder drains it and the queue carries an answer (RULES/49, 56)"
```

`--who` is the holder's roll per machine and never confuses `no answer` (the road failed) with
nobody holds the arm (the machine answered and has no holder). The relay routes any task whose
target has no pane through this door and records the refusal as its miss. A worker never takes
the arm: the door reads the lock, it never mints one.

Guard: `bin/bridge/tests/test_ratatoskr_arm.sh` (11 cases, both joined doors stubbed, so no
real holder is ever spoken to). Fix note
`docs/fixes/bridge/2026-11-16-the-arm-door-refuses-by-name.md`, how-to
`docs/features/ratatoskr-arm.md`.

## The bridge names itself (plan 303 §12.3 step 6, 2026-11-16)

Every session's A2A bridge was spawned with one bind address, no name, no id and no state dir,
so two sessions on a box collided on the port, shared one inbox, and every card said
`127.0.0.1`. The wrapper that fixed it lived in `~/.local/bin` — in no repository, seated by no
installer — so no other machine could have it. It is `bin/bridge/a2a-bridge-session.sh` now,
and `bin/bridge/a2a-mcp.sh` points every harness's `a2abridge` entry at it.

```
bridge_identity[6]{field,from,example}
  "harness","A2A_HARNESS, else the session's own environment, else unknown","pi · claude · hermes · unknown"
  "pane","HERDR_PANE_ID","w6R:p1"
  "name and id","<harness>-<pane> — never brokk- for a non-pi agent (RULES/44)","pi-w6R-p1"
  "address","the fleet registry's name for this machine; bound on that name's own address, every interface if it does not resolve here, loopback only on a box that advertises loopback","<machine>.<tailnet>.ts.net"
  "state","one directory per session","~/.a2abridge/state/pi-w6R-p1"
  "port","first free from A2A_PORT, reserved by mkdir; a claim whose pid is gone is swept","8391"
```

`--identity` prints the row; `--dry` prints the exact argv and claims nothing, which is how the
guard judges it without spawning a bridge. Guard:
`bin/bridge/tests/test_a2a_bridge_identity.sh` (11 cases). Fix note
`docs/fixes/bridge/2026-11-16-the-bridge-names-itself.md`, how-to
`docs/features/agent-bridge-identity.md`.

## The proof is a round trip, and an unproved hop says so (plan 303 §12.3 step 7, 2026-11-16)

A card answering is not a node answering, and a file moving is not a message delivered. The
proof is a **nonce**: `bin/bridge/a2a-talk.sh prove` (over `bin/bridge/a2a-prove.py`) sends one
through the three doors of the loop and checks it comes back unchanged.

```
prove_doors[3]{door,proves,how}
  "queue","a task is written, claimed and answered and the file moves","a real task and a real nonce through ratatoskr.sh"
  "relay","the loop answers and reports what it did","ratatoskr-relay.sh status"
  "arm","a machine name is handed to its holder or refused by name","ratatoskr-arm.sh"
```

`--live A B` adds the round trip through two live agents, waits for every hop, and reports a hop
that does not arrive as `UNPROVED` with the agent's name and the task id — never a partial
green. Exit 1 means a door failed and is named. It is an action on `a2a-talk.sh`, the door that
already proves the channel: there is no second prover.

Guard: `bin/bridge/tests/test_a2a_prove.sh` (14 cases, a temporary queue; a failed door and an
unproved live hop are both asserted to exit 1 and to be named). Fix note
`docs/fixes/bridge/2026-11-16-the-proof-is-a-round-trip.md`, how-to
`docs/features/a2a-prove.md`.

## Hermes in the loop: two shapes, one vocabulary (plan 303 §12.3 step 8, 2026-11-16)

```
hermes_roads[2]{shape,how reached,proved}
  "an agent in a pane","`herdr agent start <name> --kind hermes --pane <id>`; then the ready check, the queue and the relay treat it as any pane","yes — the round trip proved live between throwaway agents in panes"
  "a session behind a gateway","addressed by id prefix or title; its state is the runtime's own admission (`unknown` = a turn may have run), so a paused session is `blocked: lost turn, run recover`","the reader is proved against the runtime's own table; a throwaway profile is UNPROVED"
```

**A throwaway Hermes profile needs its own keys.** Measured 2026-11-16: an isolated
`HERMES_HOME` in a pane bootstraps its own runtime and stops at `hermes setup` — "no API keys
or providers found". Copying the operator's credentials into a scratch profile is his decision,
not a worker's, so the throwaway-Hermes proof is recorded as **unproved** rather than described
as working.

**The headless road is stated, not claimed.** v0.22.6 has no `hermes mcp serve`; MCP arrives
through `hermes plugins install mcp-serve`, and the API server / bots decisions are §13.6 items
2 and 3 — the operator's. A paused session is never resumed by a tool.

Guard: `bin/bridge/tests/test_hermes_road.sh` (5 cases; asserts what is true and asserts the
absence that keeps the headless road stated). Fix note
`docs/fixes/bridge/2026-11-16-the-hermes-road-measured.md`, how-to
`docs/features/hermes-in-the-loop.md`.

## Hermes is a second backend, the way herdr is one (plan 303 §14, 2026-11-16)

A bridge names a process; a **backend** names an address. Hermes has no pane — two sessions of
one Desktop profile share one gateway and one inbox — so a bridge could not tell them apart, and
one of them said so: *"my bridge inbox is empty"* while its twin had drained the message. A
backend is what a session needs, and herdr is the shape to copy.

```
backend[7]{verb,herdr,hermes}
  "list","`herdr agent list`","`hermes sessions list` joined with the runtime's admissions table"
  "get","`herdr agent get`","the session's last admission"
  "read","`herdr agent read`","the tail of `hermes sessions export`"
  "prompt","`agent prompt`, else `agent send` + Enter","`hermes chat --resume <id> -q -Q`; a paused session is REFUSED"
  "wait","poll to the requested state","poll to the requested state"
  "explain","why herdr says blocked","why it is paused, and the exact recovery"
  "recover","—","show the lost input, then `hermes sessions discard` — only with `--yes`"
```

**One resolver**, `bin/seat/backends/resolve.py`: `herdr:<pane>`, `hermes:<id-or-title>`, or
bare — and bare is herdr, so nothing that worked before changes shape. The door is
`bin/seat/backend.sh <verb> <target>`; `ratatoskr who` and `ratatoskr send` resolve through it,
and `bin/mcp/ymir-mcp.py` carries `ymir_hermes_list|send|recover` for every MCP harness.

**Arrival (§15.4).** `.agents/harnesses/hermes.yaml` describes the harness;
`.agents/migrations/0023-agents-talk.sh` heals an existing home (dead port claims, a stale arm
pane, the relay unit, a Hermes restart that is owed) and is idempotent; `agentroad` is
registered in `config/surfaces.yaml`, so Eir checks the road and Gróa mends the mendsafe part.
The migration never restarts Hermes while a turn is live: it counts the live admissions and
writes `state/hermes-restart-pending` instead.

**The surface's own rule.** An enabled-but-FAILED unit is worse than an absent one — measured on
this seat, where the relay's `ExecStart` pointed at a pinned runtime that predated the script.
`agentroad` fails on `systemctl --user is-failed` and names the remedy.

Guards: `bin/seat/tests/test_backend_door.sh` (19 cases, stubbed harnesses and a fixture of the
runtime's own table). Fix note `docs/fixes/agents/2026-11-16-hermes-is-a-second-backend.md`,
how-to `docs/features/agents-talk-to-everyone.md`.

## The desk survives a death — the five failsafes (plan 001 §4, 2026-11-17)

**The death.** At 07:20:59 on the heart the kernel's OOM killer fired with swap at 216 kB of 4 GB. It
killed one `opencode` inside `herdr-server.service`'s cgroup; systemd answered by stopping the unit with
`result 'oom-kill'` and restarting it; **27 panes came back as bare shells** while `herdr agent list` still
said *idle*. One death took every hand, and nothing told the operator.

**The shape of the desk.** `herdr-server.service` is one memory pot with every agent in it. A pane is a
shell; the agent is the desk's child. So the truth about "who is working" is never the desk's list — it is
`ps` and `/proc`. That is the runbook's first rule (`the-desk.md` §1) and the failsafes keep it.

| Door | Failsafe | What to know |
|---|---|---|
| `bin/seat/desk-ceiling.sh` | the desk keeps a ceiling | `MemoryHigh` 30 % of `MemTotal`, `MemoryMax` 40 %, `MemorySwapMax` 25 % of swap, plus `OOMPolicy=continue` in a **drop-in** (`20-desk-ceiling.conf`) because the seat-keeper rewrites the unit file. Applied live with `set-property`; **never** restarts the desk |
| `bin/seat/agent-scope.sh` | each hand in its own cgroup | `systemd-run --user --scope` with 10 % / 15 % / 12.5 %; `herdr-run.sh` wraps the command it seats. No user manager → a `clean skip` that names the failsafe as **absent** |
| `bin/seat/desk-inventory.sh` | who stood where | `save` snapshots panes holding a **live** agent (session file + cwd), atomically; `check` asks `/proc`; `lost` names what is gone. `save --claimed` records the desk's claim for a desk that already lost its hands |
| `bin/seat/desk-watch.sh` | a restart is noticed | `check` prints ONE line naming every lost pane; `raise --limit N` resumes through `herdr-run.sh`, bounded because 27 at once would swap the machine to death; `install-units` renders the `desk-failsafe` timer from `config/units.yaml` (the register, plan 269) |
| `bin/voice/rodd-arm.sh hold` | the arm cannot be held by a watcher | a **speech gate** at the top of `cmd_hold`: the lock module resolves the caller's ancestry; if no harness stands there, the hold is refused and the fact is named |
| `bin/voice/rodd-tell-deadline.sh` | a tell cannot wait forever | a `rodd-` signal wake still queued past its deadline (300 s) escalates **once** to the operator; `list` reads and never acts |
| `bin/notify/telegram-transport.sh` | a stale mouth is freed | a dead transport pid in pi-telegram's `state.json` is removed at once (0.04 s measured); a **live** holder is refused, never stolen. `pi-launcher.sh` runs it before `exec pi` |
| `bin/seat/desk-notify.sh` | the death is spoken | one line from `journalctl -k` (who died), systemd's `oom-kill` verdict (which unit) and the panes lost; said **exactly once** per event; `replay --since/--until` for a proof, `YMIR_DESK_NOTIFY_SINK` so a test never alarms |

**What the failsafes do NOT decide.** Whether a pane comes back **as an agent** (resumed) or **closed**
(after a restart) is plan 001 §6 — the Allfather's decision. The timer therefore *names* lost panes and
never raises them; `raise` is a hand's deliberate act.

**The residue, named.** `hdr agent start` (the `agent|eindri` road) starts the harness itself, so that road
is bounded by the desk ceiling but not by a per-agent scope. And the arm **daemon** writes its own lease
(`role=unknown`, session = a shell) without passing `hold`; refusing that is the engine's change
(plan 310 §5), and the tell-deadline escalation is what makes it harmless meanwhile.

**Proofs.** `bin/seat/tests/test_desk_failsafes.sh` (44 assertions) covers the arithmetic, the drop-in, the
liveness judgement, the truncation of the raise, the transport release and refusal, the speech gate and the
once-only message. On the heart: `MemoryMax=4977590272` with `OOMPolicy=continue`, a scoped hand killed at
`scope_rc=137` while the desk kept `MainPID=1155541` and its peak, `desk-verdict "27","0","27"`, and the
07:21 replay producing exactly one line.

## 8 · Sýn's mind — the supervisor loop (2026-11-17, plan 004)

The arm keeps the standing watch and raises the line that needs a session. It cannot decide what to do
about what it sees, and eight observers that each test one thing are a **monitor**, not a supervisor.
The Allfather's correction, 2026-11-17: *"the supervisor must work for the intended outcome … and an
agent must be involved in the loop."*

The loop is five steps, and the middle one is a hand:

| step | who | what it may not do |
|---|---|---|
| measure | `supervisor.measure()` | judge anything; act on an `unknown` state |
| judge | `bin/agents/syn-judge.sh` (one model turn, read-only) | name a verb the house does not name |
| act | `supervisor.act()` under `bin/voice/rodd-arm.sh who` | act with no arm; touch `criticality: always` |
| prove | the SAME measurement again | call a fault fixed while the surface is still down |
| record | `hodd/machines/<host>/fixes.md` + one rune | write into the code tree |

**Where it lives.** The behaviour is the engine's (`src/ymir_runtime/supervisor.py`), reached by
`bin/pi/syn-supervisor.sh` → `bin/engine/ymir-engine.sh supervise [--once|--every N] [--toon]`, beside
`bin/pi/syn-watch.sh`. The judgement's road is its own door: `bin/agents/syn-judge.sh` takes the prompt on
stdin, resolves the model through `bin/model/agent-model.sh`, checks it with `bin/model/model-allow.sh`,
and serves it `-nt --no-mcp --no-extensions --no-session` — a judgement that could run bash would be a
second pair of hands in a loop that gates its acts on the arm. No prompt and no threshold live in the
door; the prompt is composed from the measurement and the library by the module.

**The vocabulary is the house's, not the model's.** `none · start-container · restart-container ·
start-unit · restart-unit · escalate`. A verb outside it is refused; a `*-unit` verb pointed at a
container is refused (measured the first day: the judge said `start-unit` for a docker container — the
verbs read right and run wrong, so every surface now carries its `kind`); a target the measurement does
not name is refused. A surface marked `criticality: always` is escalated, never acted on: whether Sýn may
stop such a unit is the Allfather's (plan 004 §5.1).

**One message, never a retry.** The escalation road is the house's own durable wake: a `check:` line in
the helm's `.wake-queue` plus one rune (`supervisor-escalate`). Where that queue is, is a rule and not a
path: `supervisor.helm_state()` is the Python twin of `bin/agents/eindri-wake-lib.sh:eindri_helm_state`,
so a worker's own `BROKK_STATE_OVERRIDE` — which is its `BROKK_MACHINE_STATE_DIR` — never swallows a
message meant for the helm (plan 272, fault 1; measured the day this was built).

**The registry is read, never written.** `measure()` reads `<home>/hodd/identity/services.yaml`, keeps
only the rows whose `host` is this seat, and asks `bin/records/registry-audit.sh --quiet --registry
<path>` the same question about the same file. A registry that names another host names no surface here,
and the loop says so instead of acting on a neighbour's estate.

Guards: `src/ymir_runtime/tests/test_supervisor.py` (26 cases — the whole loop, a failed proof, the
`always` escalation, no-arm refusal, an off-vocabulary verb, a kind mismatch, the helm-state rule). The
operator's page is `docs/features/the-supervisor-loop.md`; the machine's page is
`hodd/docs/runbooks/the-supervisor.md` in the home; the fix note is
`docs/fixes/runtime/2026-11-17-the-supervisor-gets-a-mind.md`.

## The heavy slot, and the proof a candidate earns once (plan 002, 2026-11-17)

Two mechanisms close the fault that killed the heart on 2026-11-17: a gate suite running every quarter
hour on a box that must not build, beside a release build and seven errands, with swap already 3.0 of
4.0 GB.

**`bin/heavy-slot.sh` is the machine's queue for heavy work, and it is COUNTED.** `run -- <command…>`
takes a free lane, prints whose job it waits for when **every** lane is held, runs the command with the hold
**inherited** (so a heavy door called from inside a heavy job nests instead of deadlocking on its own lane),
and releases on exit including on `INT`/`TERM`/`HUP`/`QUIT`. `status` names every lane and its holder (pid,
start time, started, host, name, cmd, how long) and exits 3 when any lane is held, so a script can ask
without parsing prose; `lanes` prints the count and where it came from.

**The count is the MACHINE's, never the repo's (Rule 07 · Rule 25).** `YMIR_HEAVY_SLOTS` when set, else this
host's own `lanes` in `$YMIR_HOME/hodd/data/fleet.json`, else the documented default of 1 — a registry that
cannot be read is one lane, the safe floor. Lane 1 keeps the original path
`${XDG_STATE_HOME:-$HOME/.local/state}/ymir/heavy-slot.lock` (`YMIR_HEAVY_SLOT` overrides it), and lane N is
the same name with `.<N>` before `.lock`, so an existing single lock **is** lane 1 and an old caller and a
new one cannot disagree. Lanes are per machine and per user.

A lane whose holder is **gone** is reaped, and the record carries the process **start time** beside the
pid because a pid is reused: a lane naming a live pid with a different start time is stale. The release
path re-checks pid + start time, so a job never deletes someone else's lock. `--no-wait` refuses (exit 3);
`--wait-max N` gives up after N seconds, naming the holders.

**One lane is one heavy job, never one builder.** That conflation was the first version's fault (the
Allfather, 2026-11-18: *"we can only have one builder at the time. here. … the server can handle more
builders"*): an exclusive lock made "one heavy job" and "one builder" the same sentence and left eight
cores behind one seat. How many **builders** a machine may hold is its own number, `builders` in the same
registry row, read by `bin/agents/builder-budget.sh` (`read` · `status [--json]` · `check`); an unreadable
registry is `unknown` and exit 4, never a green zero. `bin/agents/einherjar-spawn.sh` prints a
`builder-budget,full,…` line at the budget and refuses only under `YMIR_BUILDER_BUDGET_ENFORCE=1` — that
line raises every worker in the house, so a refusal there waits for a real spawn to prove it.

Two doors ask for a lane themselves: `bin/engine/update-loop.sh` re-execs under it for every heavy verb
(`run`, `prove`), so its whole pass is one heavy job; `bin/engine/release-build.sh` takes it for any
standalone build. Gates: `heavy-slot` (`bin/engine/tests/test_heavy_slot.sh`) and `builder-budget`
(`bin/agents/tests/test_builder_budget.sh`). Pages: `docs/features/heavy-slot.md` and
`docs/features/builder-budget.md`.

**`bin/engine/update-loop.sh` no longer proves on the heart — it FLIPS a proven release.** A candidate is
proven **once**, and the proof is a record in `$YMIR_PROOFS_DIR` (default `~/.local/state/ymir/proofs`,
beside `releases.log`; set it in `<home>/config/releases.env`): `key=value` lines plus a `digest=` over
them, so a proof written on another machine is **verified** rather than trusted — an edited record fails
its digest and counts as no proof. `release_proof_write|verify|get` live in `release-lib.sh`, the one
place that already knows where a release lives.

| verb | answer |
|---|---|
| `decide [<sha\|ref>]` | `up-to-date` · `already-proven` · `already-proven-fail` · `prove-once`, with the record quoted |
| `proof [<sha\|ref>]` | the record for that sha, verified, field by field |
| `proof-record <sha\|ref> --result pass\|fail [--source L] [--detail T]` | record a proof taken **elsewhere** (the forge, the machine that built it) |
| `prove [<sha\|ref>] [--force]` | prove it here, once, and record what was measured |

The run pass reads the ledger **before any heavy work**: a **passing** record → `PROVE,already-proven` and
the flip; a **failing** record → `PROVE,already-proven,fail` → `HOLD`, exit 4, and no build and no suite
at all for that sha (re-proving is `prove --force`, a person's decision, never a clock's); **no record** →
`PROVE,once`, the suite runs once **in a git checkout** of that commit (the tree itself when it stands
there, else a throwaway linked worktree — never `~/ymir-releases/<sha>`, which carries no `.git` and made
`bin/gates/inventory.sh` fail on `git ls-files`), and the outcome is recorded either way.

Gates: `heavy-slot`, `update-loop-proof`. Fix notes:
`docs/fixes/engine/2026-11-17-the-heavy-lock-the-runbook-named-now-exists.md` and
`docs/fixes/engine/2026-11-17-a-candidate-is-proven-once.md`. The runbook these correct is the heart's
`updating.md` (in the home), whose first law had named `bin/heavy-slot.sh take` — a verb that never
existed.
## 2026-11-18 — `src/ymir_runtime/hermes/`: the first harness written as core verbs (plan 317)

This is a new subpackage, run as `python3 -m ymir_runtime.hermes <verb>`. Its verbs are `seat`, `doctor`, `wait-worker` and `session-hook`. Every subprocess goes through `hermes/common.py:run`, which always takes a timeout and keeps stderr. Every refusal is a `HermesError` carrying a remedy. Paths come from `ymir_runtime.paths`.

`wait-worker` is deliberately not in `watch.py`, which is the arm. The waiter runs as a transient systemd user unit (`ymir-wait-worker-<session>-<stamp>`). It delivers a turn by the descriptor's `inject:` road, and its state lives under `$XDG_STATE_HOME/ymir/hermes/wait-worker/`.

The tests are `src/ymir_runtime/tests/test_hermes_*.py` (pytest, 28 cases).



## Appended 2026-11-18 — the home's top-level map page is not Ymir's

The earlier line that lists the home's top-level map page among its document map is corrected: that page and the tool that wrote it belong to the other project and have moved out of Ymir (RULES/58). The home's document map is its layout shelves, the knowledge index and the plan-ledger READMEs.

## 2026-11-19 — the wake queue is presented people first (plan 328)

Appended; the sections above stand. `bin/time/saga-wake-drain.sh` no longer presents the durable
queue in arrival order. Each door that files a wake names its **class** as a trailing
`class=<voice|ask|report>` tab field (`rodd-arm.sh tell`, `eindri_queue_wake`, the mail desk,
`ymir-state.sh queue append --class`); an unmarked older line is classed by its source.

| Verb | Output |
|---|---|
| `drain` | `wake classes: voice n · ask n · report n` first, then voice, ask, report (FIFO inside a class); two or more errand reports fold to one `REPORTS <n> … — <ids>` line |
| `drain --full` | the same order, nothing folded (what `start` writes to the ledger) |
| `classes` | read-only `voice=N ask=N report=N` (the pi arm extension reads it to deliver a voice as a `steer`) |
| `ack` | unchanged: a multiset diff of exactly what the last drain presented |

The proof is `.agents/tests/saga-wake-drain-classes.test.sh`.

## 2026-11-20 — a borrowed dependency closure is the WHOLE closure, or it is not borrowed

Appended; the release model above stands. The economy in `release.sh build` — when the new release's
lockfiles match the running release's, hard-link its `node_modules` instead of installing again — was
one directory short, and that one directory stopped `main` from building.

npm **hoists** most packages to the root `node_modules`, but it **nests** a package inside the
workspace that owns it whenever it cannot hoist it. Measured: `@xterm/xterm` 6 lives at
`apps/hlidskjalf/node_modules/@xterm/xterm` and nowhere else. The borrow copied `$prev/node_modules`
only, so every release built after a matching lockfile had no app-local modules at all — Hlidskjalf's
`tsc --noEmit` failed with `TS2307: Cannot find module '@xterm/xterm'`, and the release still reported
that it had borrowed a proved closure.

```
release_borrow[4]{step,rule,why}:
  "the completeness check","every workspace whose packages the destination's lock nests inside it must exist in the source","a borrow that cannot deliver what the lock declares is refused BEFORE anything is copied"
  "the refusal","the door falls back to npm ci and exits 13 on its failure","an incomplete closure is a broken release, never a cheap one"
  "what is copied","the root node_modules AND every nested node_modules found under the source's tree, hard-linked","the app-local package is inside the app's folder, not inside the root one"
  "the test","bin/engine/tests/test_release_borrow_closure.sh (8 assertions)","the economy must be proved whole, not assumed"
```

The same rule holds for any future shelf of nested modules (`packages/`, `systems/`, `tools/`, `src/`):
the lockfile decides what a complete closure is, and `borrow_closure` reads it rather than guessing.
Fix note: `docs/fixes/hlidskjalf/2026-11-20-a-release-borrowed-a-closure-that-was-not-whole.md`.

## 2026-11-20 — three Eir rows that lied, and the install that made them lie

Appended; the sections above stand. Eir (`bin/agents/eir-doctor.sh`) is only worth its verdict if
each red row is a real fault and each `fix` clears the row it named. Three rows failed that on the
night of 2026-11-19, and all three were mended in one change.

**`gates` — a false red, and a hook that ran nothing.** The install copied `.githooks/pre-push`
into `<git-dir>/hooks/pre-push`, where the hook's own `dirname ${BASH_SOURCE[0]}/..` answered
`.git` — a directory with no `bin/gates/guards.sh` — so the seated hook skipped **every** ward and
said nothing, while the row asked whether the copy contained a string the shipped hook had since
dropped and stayed red for ever. The stones now lie as they should:

- the install is `git config core.hooksPath .githooks`, which is what the hook's own header names.
  A **relative** `hooksPath` is resolved against the worktree that is *pushing* (git runs a hook
  with cwd = that worktree's top level), so a Yggdrasil worktree runs its own hook and never the
  main tree's — the fault the 2026-10-20 fix chased;
- the copy road survives only where the config cannot be written, and it is correct there too,
  because every shipped hook resolves its root with `git rev-parse --show-toplevel` and keeps the
  source-relative answer as its fallback;
- `s_gates` judges the install: `core.hooksPath` (asked through `git rev-parse --git-path hooks`)
  must seat a pre-push that **is** the shipped text, or a hook in another directory that still
  judges the pushing worktree, calls `bin/gates/guards.sh` and gates the branch. A copy that has
  drifted from `.githooks/pre-push` is a stale gate, not a pass.
- `secret-guard.sh --install` writes the same one file instead of generating a second pre-commit
  body, and writes nothing when `hooksPath` already names `.githooks` (that write would have
  overwritten a **tracked** hook in the working tree). `.githooks/pre-commit` now also carries the
  weaver and the five staged wards the generated body used to run, so seating the hooks by
  `hooksPath` loses no refusal.

**`runtimepin` — Eir did not know the apps home.** `ymir-rodd.service` runs
`~/.local/share/ymir-apps/rodd/current/start.sh`, the home `bin/apps/app-path.sh` gives every app
that left this tree. Because the unit also names the pin (`Environment=YMIR_RUNTIME_DIR`), it was
reported `UNREGISTERED — names a Ymir tree but is not in config/units.yaml`, and `units.sh write`
would have **retargeted** it into a pin that no longer carries `apps/rodd`. A unit or launcher whose
paths live under the apps home — read from `bin/apps/app-path.sh --list`, never a hardcoded path —
is the app's own: judged `ok` with its reason, and never retargeted. The row's detail also names the
pin's verdict now, instead of saying every unit is on the pin beside a red row.

**`agentroad` — a mend that could not clear its own row.** The fault text said
`bin/engine/units.sh write ratatoskr-relay`, which only writes the unit file: the row stayed red
until someone enabled it. The `safe` mend writes the unit **and** enables and starts it
(`systemctl --user enable --now ratatoskr-relay`), and the fault text names both commands.

The proofs are in `bin/agents/tests/test_eir_true_mends.sh`: a throwaway repository pushes from a
worktree and the wards' own words appear; a copied hook does the same; `s_gates` accepts and refuses
the three install shapes; a fake unit under a temp apps home stays the app's own through `check` and
`write --dry-run`; and the agentroad mend is watched through stub doors.

## 2026-11-20 — every road that makes a worktree records it, and one reaper removes it (plan 339.4)

Appended; the sections above stand. A worktree is no longer made and forgotten. Each road that
creates one calls `bin/forge/worktree-reap.py record` straight after `git worktree add`, with the
errand id, the road and the owner. The record is best effort and never refuses a seat.

| Road | Records as | Owner |
|---|---|---|
| `bin/agents/einherjar-spawn.sh` | `einherjar-spawn` | `$YMIR_WORKTREE_OWNER` |
| `bin/agents/eindri-start.sh` (through `project-target.sh`, `herdr-run.sh` or the engine) | `eindri-start` | the errand's role |
| `bin/seat/herdr-run.sh` called directly | `herdr-run` | `--role` |
| `bin/forge/gather.sh` (through `yggdrasil.sh create`) | `gather` | `helm` |
| `src/ymir_runtime/seat.py` (the engine) | `engine`, unless the caller named a road | the errand's role |

`bin/seat/seat-reap.sh --sweep` runs `worktree-reap.py sweep --quiet --apply` after the seats
close; `--list` runs the dry run. A tree goes when its errand's last status line is `done:` and
its HEAD is merged, parked (`refs/parked/<errand>`) or pushed, or `failed:` seven days ago.
Branches are never deleted, a dirty tree is named and kept, and exterior folders are walked from
`$YMIR_HOME/config/worktree-roots.yaml`. `gather.sh` now writes `done:` to `state/<batch>.status`
once its PR is open, so the integration worktree is reaped too. The proof is
`tests/test_worktree_reap.py`; the how-to is `docs/features/worktree-reaper.md`.

## 2026-11-20 — the stall test: the arm watches, Rödd speaks

Appended; the sections above stand, and this one answers a question they did not ask. `bin/agents/eindri-liveness.sh`
asks *is an AGENT still standing in the pane?* — the right question for the fault it was built for. Two errands on
2026-11-20 showed that a pane can be **alive and frozen at once**: `gimle-catch-up` sat 8 h 45 m on one `ssh` command
(a background process held the session's stdin and stdout) and `retired-paths` 1 h 50 m on `bash test_dispatch.py`
(a python file run by bash, waiting on input). Both panes held a live agent, so both were judged ALIVE, nothing woke
the helm, and the operator heard nothing.

**The doors, and who owns what.**

| Door | Owns | Runs |
|---|---|---|
| `bin/agents/eindri-stall.sh` | the stall judgement and the three acts, once per stall | on demand, and by the Nornir row |
| `bin/time/nornir-job-eindri-stall.sh` | the ten-minute clock; silent on a moving fleet | Nornir `@every:10`, ungated — each machine watches the errands it spawned |
| `bin/agents/cmd-limit-lib.sh` | the ONE command-limit number: 1800 s by default, 7200 s declared, never unlimited | sourced by the brief, the stall test and the pi launcher |
| `bin/agents/eindri-send.sh` | the steer: one attributed line into the worker | called by the stall test on first detection |
| `bin/notify/send.sh` | Rödd's voice: ONE Telegram line with look/stop/let-it-run buttons | called ten minutes after the wake, if nothing moved |

**The judgement.** For each errand whose last status line says `working`, read the pane by the id in
`state/<id>.meta` and hash its last lines after normalizing the harness's own decoration — spinner glyphs, ticking
durations and clock faces are removed, because a redrawing spinner is not progress. The footer's token counter
(`↑438k ↓68k`) is a second witness: a turn that advances is movement even when the last screenful stands still. The
per-errand record lives at `<home>/state/eindri-stall/<id>.state` (`last_hash`, `last_tokens`, `changed_at`,
`stall_start`, `woke_at`, `escalated_at`). **Stuck** = no change for 20 minutes, or one `Elapsed` past
`cmd_limit_minutes`. The record's `stall_start` is the key: one wake, one steer, one operator message per stall, and
a pane that moves again clears it so the next stall can speak.

**The three acts, in order:** a durable wake through `eindri_queue_wake` carrying the errand, the pane and the last
15 lines; one line into the worker through the send door (*"STALL CHECK from the arm: …"*); and ten minutes later,
if still unmoved, one message through the notify door with three buttons. `check` judges and writes nothing;
`reset <id>` is the operator's "let it run".

**What it will not do:** judge a closed claim, act on a pane it cannot read (that is `UNKNOWN`, printed with its
reason — RULES/25), or speak twice about one stall. A clean fleet is silent, which is the whole discipline: a row
that speaks on a healthy fleet is a nag, and a nag is muted.

**The time limit, and where it can be held.** The brief every worker is handed carries rules 7 and 8
(`bin/agents/erindi-brief.sh`): 30 minutes by default, 2 hours declared with `timeout 7200 …`, and over `ssh` a
background process detaches (`ssh host 'nohup cmd </dev/null >log 2>&1 &'`) or the session never returns. Claude Code's
own limit is set in its worker profile (`.agents/harnesses/claude-worker.settings.json`:
`BASH_DEFAULT_TIMEOUT_MS=1800000`, `BASH_MAX_TIMEOUT_MS=7200000`). pi and opencode have **no default-timeout key**, so
inside those harnesses the limit cannot be imposed — the worker is given the rule, and this door judges the wall
clock and steers it. That is said plainly because a limit that is claimed and not held is worse than none.

Gates: `the-stall-test` (`bin/gates/checks.d/0392-the-stall-test.sh` → `bin/agents/tests/test_eindri_stall.sh`,
28 assertions over fake panes and a simulated clock). Fix note:
`docs/fixes/agents/2026-11-20-the-arm-watches-for-a-stall.md`. How-to: `docs/features/the-stall-test.md`.

### The hotline hands an alert to an agent (appended 2026-11-21)

At the operator's word: *"The cron are still not triggering the chat … We must be sending in to the chat wrong."*
Measured: `bin/notify/send.sh` posted HIGH and CRITICAL lines straight through the Bot API, and a bot's own post never
reaches any session as a turn. Its arm leg wrote only to the local machine's `.wake-queue`, so a dev machine's alert
woke a dev machine's arm, which was dead for three hours. Nothing reached an agent that could act.

**The owner road.** For HIGH and CRITICAL (not `--ask`, which is the operator's own question), the door now hands the
line to the arm holder that owns the source, through `bin/fleet/arm-send.sh`, so it arrives as that agent's turn:

| step | what happens |
|---|---|
| the owner | the machine named in the line, or the home's `config/notify-owners.conf` (`<source> <machine>`, `*` for the rest, `self`, `off`) |
| owner's arm dead | the heart's arm holder (`heart` in `hodd/data/fleet.json`) gets it, and the line says *handed to the heart* |
| no arm anywhere | the raw line is posted to Telegram at once, as before |
| the raw post | held for `YMIR_NOTIFY_ANSWER_MIN` minutes (default 10) in `<home>/state/notify/pending/`, then posted unless an agent ran `--answered` |

**What the arm holder does with the turn.** The turn names the alert id and asks for ONE `telegram_message` to the
operator: what was found, and three buttons — look, fix, and silence for a day. The silence button runs
`bin/notify/send.sh --silence '<group>' --on <machine>`; closing it runs `bin/notify/send.sh --answered <id> --on
<machine>`. Both run on the machine that raised the alert, over the fleet's own road.

**Dedupe that holds.** One line per group (source, key with stamps folded, machine) per hour — CRITICAL included. The
next line carries `(repeated N× since the last line)`. A stamp segment in `--key` (an hour, a date, an epoch) and the
digits of an auto-keyed message are folded, so a key never carries a changing number. The hound's CRITICAL used to
skip dedupe entirely, which is how one silent watcher said the same line every 15 minutes for 9 hours.

**A failing cron row says why.** The scheduler (`bin/time/nornir-cron-start.sh`) captures each row's own stdout and
stderr, and `cron_row_tail` (`bin/time/cron-fail-lib.sh`) puts the last three stderr lines into the notice instead of
the tail of the shared log.

Proofs: `bin/notify/tests/test_alert_owner_road.py` (15 cases, a fake Telegram and a fake arm wire). Fix note:
`docs/fixes/notify/2026-11-21-an-alert-reaches-an-agent.md`.

## 2026-11-21 — the Claude seat's permission profile is chosen by role

The Claude seat's permission profile is chosen by ROLE (RULES/08). `einherjar-spawn.sh --role <figure>` (recorded as `role=` in the task record, kept on `--relaunch`, never exported or inherited) and an explicit `herdr-run.sh --role` (never the role guessed from the brief) choose it through `src/ymir_runtime/claude_seat.py profile_for`: the judge (`forseti`, seated by `eindri-review-spawn.sh --role forseti`) gets `.agents/harnesses/claude-judge.settings.json`, which allows the merge door (`bin/forge/judge-merge.sh`, `bin/agents/pr-seal.sh seal`) and still denies raw `gh pr merge`; every other role gets `claude-worker.settings.json`, which denies both. Fix note: `docs/fixes/seat/2026-11-21-the-judges-seat-opens-the-merge-door.md`.

## 2026-11-24 — the spawner counts a herdr server only when herdr can be driven (plan 366)

`bin/agents/einherjar-spawn.sh` finds herdr in `~/.local/bin` and `~/.cargo/bin` when a unit PATH lacks it, prefers tmux when a server runs but the binary is out of reach, and a dry run prints its plan with no backend. This ended the heart refusing to follow `main` (its proof of `opencode-launcher` failed on "herdr is not on PATH").

## 2026-12-10 — the core: one Python machine, one resolver, `ymir doctor` (plan 318 step 1)

The core is the `ymir` package at the root: `pyproject.toml` (hatchling; it also packages `src/ymir_runtime`),
`.python-version`, `uv.lock`. `bin/ymir <verb>` is a one-line shim to it.

| Module | Holds |
|---|---|
| `ymir/resolve.py` | the ONE resolver for core code: tree root, source clone, home and shelves, runtime pin, state, fleet registry, every port, record-door and a2a addresses. New core code asks it and never builds a path or names a port itself. |
| `ymir/proc.py` | the one subprocess helper: always a timeout, stderr kept |
| `ymir/doctor.py` | `ymir doctor`; a check is a function `Resolver -> [Result]` listed in `CHECKS` |
| `ymir/cli.py` | the verbs |

Tests are `tests/core/` (`uv run --frozen pytest`), gated by `bin/gates/checks.d/9270-pytest.sh`. A release build
creates `.venv` with `uv sync --frozen --no-dev`. User page: `docs/features/ymir-doctor.md`.
- **2026-12-18** — Runtime maintenance. Explain startup ordering and the first ledger write. See `bin/vault/state-link.sh`.
