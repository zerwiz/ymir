---
name: eindri-homes
description: >-
  Agent-only reference for persistent Eindri-home setup and retirement.
  Use when creating, seeding, validating, launching, recovering, handing backlog to, pushing inherited local material into, or retiring a Eindri-home home, or when editing data/eindri-homes.md.
  Covers local leases, whole-home remote routes, transactional seeding, record intake for an existing or inherited domain, project clone restrictions, Eindri-home harness pins, inherited local-material push, idle charter, handoff helper, and teardown safety.
user-invocable: false
metadata:
  internal: true
---

# eindri-homes — worker homes — provisioning and upkeep of Eindri homes

Use this reference before creating, seeding, validating, launching, handing backlog to, recovering, pushing inherited local material into, or retiring a persistent Eindri-home, and before editing `data/eindri-homes.md`.

Keep the always-inline routing rules in `AGENTS.md` authoritative: route by natural-language `scope:`, local-only projects stay with the main Brokk, and eindri-homes are idle by default.

## Routing table

`data/eindri-homes.md` has one parser-compatible line per persistent Eindri-home.
A local route uses:

```markdown
- <id> - <one-sentence charter summary> (home: <absolute-home-path>; scope: <natural-language responsibility>; projects: <project-a>, <project-b>; added <date>)
```

A whole-home remote route uses:

```markdown
- <id> - <one-sentence charter summary> (host: <ssh-alias>; root: <absolute-remote-code-root>; home: <absolute-remote-home>; scope: <natural-language responsibility>; projects: <project-a>, <project-b>; added <date>)
```

Each registry entry stays concise and single-line: the summary is one sentence naming the durable charter, `scope:` is the natural-language intake responsibility, `projects:` is the non-exclusive clone list, and any extra prose is limited to genuinely domain-specific hard rules that change routing or safety for that Eindri-home.
Natural-language summary and `scope:` text may contain parentheses and semicolons; keep the generated `(home: ...; scope: ...; projects: ...; added ...)` suffix intact so operational consumers resolve its explicit field markers.
The `home:` path points to the seeded home containing `data/charter.md`; no extra registry pointer field is needed.
For a remote route, `host:` is an OpenSSH config alias and `root:` is that host's separate tracked Brokk code root.
A remote Eindri-home agent always runs on the Herdr backend and every seed, launch, and liveness relaunch first gates its host on `bin/backend/fm-remote-doctor.sh` readiness, so an unready host refuses with that doctor's own gap text rather than half-creating a route; the workers that Eindri-home supervises keep the home's ordinary backend selection.
This release places whole Eindri-home homes remotely and never individual workers.
[`docs/remote-eindri-homes.md`](../../../docs/remote-eindri-homes.md) owns current operator setup and transport behavior.
The home-seeded `data/charter.md` is the sole owner of boilerplate idle-by-default behavior, the normal delegation lifecycle, and standard escalation contracts, so point to that charter rather than restating those contracts in the registry entry.
The `scope:` field is used during intake.
The `projects:` field is a non-exclusive clone list, not ownership.

## Charter and seed

Scaffold a Eindri-home charter with:

```sh
bin/agents/erindi-brief.sh <id> --Eindri-home {<project>...|--no-projects}
```

The scaffold writes a charter brief instead of a task brief.
Set `BROKK_EINDRI_HOME_CHARTER='<charter>'` to fill the charter text and `BROKK_EINDRI_HOME_SCOPE='<scope>'` when the routing scope differs.
If you scaffold without `BROKK_EINDRI_HOME_CHARTER`, replace the `{TASK}` placeholder before seeding.
Pass `--no-projects` instead of a project list to scaffold a project-less charter for a domain whose subject is the Brokk repo itself, whose home is a Brokk worktree and whose Eindri take pooled worktrees of the same repo.
`--no-projects` is mutually exclusive with a project list, and omitting both still fails loudly, so an accidental omission is never mistaken for a deliberate project-less seed.
Re-seeding a populated home as project-less is refused non-destructively when the home contains project clones or `data/projects.md` entries.
Retire or clean that home first, and re-scaffold a stale project-bearing charter with `--no-projects` before seeding.
Keep custom charter text focused on the persistent responsibility, available project clones, and genuinely domain-specific hard rules.
The scaffolded charter, later copied to `data/charter.md`, owns the standard lifecycle and escalation wording.
Preserve the generated charter sections unless the domain genuinely needs a hard rule.

Provision a local persistent home and registry entry after the charter is filled:

```sh
bin/backend/fm-home-seed.sh <id> <home|-> {<project>...|--no-projects}
```

Provision a whole remote home through its configured SSH host with:

```sh
bin/backend/fm-remote-home-seed.sh <id> <ssh-alias> <remote-root> <remote-home> {<project>[=<origin-url>]...|--no-projects}
```

You resolve each project's origin yourself - from the Allfather, the project registry, a clone that exists elsewhere, `gh-axi`, or an explicit paste - and name it as `<project>=<origin-url>`; the seed validates and transports what you supply.
A remote seed therefore creates nothing in this home beyond the route, the charter brief, and a launch record once it is launched: never clone a project into `projects/`, initialize no-mistakes here, or run a fleet sync just to seed a remote Eindri-home.
A bare `<project>` remains a convenience for a project this home already has cloned, whose configured origin is read instead.
[`docs/remote-eindri-homes.md`](../../../docs/remote-eindri-homes.md#provision-a-route) owns the rest of the operator contract, and [`bin/backend/fm-project-origin-lib.sh`](../../../bin/backend/fm-project-origin-lib.sh) owns the accepted origin forms.
Pass `--no-projects` in the project position to seed the project-less home described above; the same mutual-exclusion and fail-loud-on-omission rules apply.
It may only seed a home with no project clones or project-registry entries, and refuses conversion of populated homes without changing them.
`-` durably leases a fresh Brokk worktree via `Yggdrasil get --lease` under the Eindri-home id.
The lease survives with no live process and is never recycled by later `Yggdrasil get` or `prune`.
The slot stays reserved across restarts until the lease is released.
Release happens only on explicit retirement or seed rollback, never on routine restart or recovery.

`bin/backend/fm-home-seed.sh` copies the charter into the Eindri-home home as `data/charter.md`.
It also writes the gitignored `.brokk-Eindri-home-parent` durable binding before the required `.brokk-Eindri-home-home` identity marker; the parser header in [`bin/backend/fm-secondmate-parent-lib.sh`](../../../bin/backend/fm-secondmate-parent-lib.sh) owns the record contract, and both files must remain in place.
`bin/agents/einherjar-spawn.sh --Eindri-home` launches it through the Eindri-home harness path, resolving `config/Eindri-home-harness` -> `config/eindri-harness` -> the primary's own harness unless an explicit per-spawn harness override is passed.

`config/Eindri-home-harness` may also pin a concrete model and effort for the Eindri-home agent, in the SAME file rather than a new one: the format is a single whitespace-separated line `<harness> [<model>] [<effort>]`, with only the first non-empty, non-comment line parsed.
A bare `<harness>` (today's format, e.g. `claude`) behaves exactly as before - harness only, no model/effort flag - so this is fully backward-compatible.
`bin/fleet/hamr-harness.sh Eindri-home-model` and `bin/fleet/hamr-harness.sh Eindri-home-effort` print the optional 2nd/3rd tokens (empty when absent, or when the file is absent/`default`/harness-only); they read only `config/Eindri-home-harness`, never `config/eindri-harness`, which stays a bare adapter name.
For a `--Eindri-home` spawn, `bin/agents/einherjar-spawn.sh` populates `MODEL`/`EFFORT` from those tokens only when the harness itself came from the Eindri-home config path for that spawn.
For a local route, an explicit per-spawn `--harness` flag, positional harness arg, or raw launch command starts clean on model and effort too, unless the caller also passes explicit `--model` or `--effort`.
A remote route accepts only a verified harness adapter and refuses a raw launch command at the host boundary.
When the file's tokens do apply, an explicit per-spawn `--model` or `--effort` flag always wins over the file's token for that axis.
Because this resolves from the file on every spawn, the pin is durable across every respawn (recovery, `/updateymir`, restart) exactly like the harness axis itself - e.g. `config/Eindri-home-harness` containing `claude opus` keeps a Eindri-home pinned to Opus even if the primary's own default model later changes.
This is Eindri-home-only: Eindri/scout model resolution is untouched by this file.

This section is the single owner of the Eindri-home sync and inherited-local-material propagation contract; `AGENTS.md` sections 3 and 4 point here.
Before a local launch, `einherjar-spawn.sh --Eindri-home` locally fast-forwards the home to the primary Brokk checkout's current default-branch commit when it is safe; dirty, diverged, or in-flight homes launch unchanged with a warning.
The locked session-start deferred network stage runs the same bootstrap sweep for every live local Eindri-home home, discovered from `state/<id>.meta` records with `kind=Eindri-home` (`data/eindri-homes.md` only backfills `home=` for older records).
That no-fetch path is a purely local fast-forward of tracked files, never an origin fetch, and it never touches the gitignored operational dirs, so a Eindri-home's backlog, projects, and in-flight work are never disturbed; a linked worktree advances immediately, while a standalone clone that lacks the target receives Brokk updates through `/updateymir`'s origin refresh.
A remote launch and the deferred bootstrap sweep ask the configured host to fast-forward its persistent home to that host's code-root commit under the same clean and ancestry guards.
`/updateymir` first updates the remote code root from its own origin, then runs that guarded home sync.
SSH exit 255 preserves the route and reports unknown completion; it never triggers local respawn or failover.
The same placement-specific launch and deferred bootstrap sweep also propagate the primary's declared inherited local material: `config/crew-dispatch.json`, `config/eindri-harness`, `config/backlog-backend`, `config/backend`, `config/herdr-presentation-spaces`, `config/startup-memory-budget`, and the one shared Allfather-preference file `data/Allfather-shared.md`.
Because these paths are gitignored, that propagation is a separate, primary-authoritative copy independent of the tracked-files fast-forward: it re-converges every live home whether or not its tracked files advanced, and it touches only the declared items.
Propagation failures warn without blocking Eindri-home launch or session-start continuation, and the destination keeps whatever safely validated state the helper left behind.
Inheritance copies the literal `config/eindri-harness` file, so a Eindri-home's own Eindri use the primary's Eindri harness only when it names a concrete adapter such as `codex`; an unset or `default` value has nothing concrete to inherit, and the Eindri-home's own Eindri fall back to the Eindri-home's own or detected harness instead.
Inherited `config/backend` becomes that Eindri-home home's local runtime-backend default for future spawns only; it never retargets, rewrites, migrates, stops, or restarts an already-live worker endpoint.
A present primary value always converges byte-exact into validated Eindri-home homes, and primary absence removes the destination so those homes keep runtime auto-detection.
Explicit per-spawn `--backend` and `BROKK_BACKEND` remain stronger than every home's local `config/backend`, including an inherited default.
`config/Eindri-home-harness` is not inherited because it is only the primary's knob for launching Eindri-home agents.
`data/Allfather-shared.md` is main-authoritative in the primary home and read-only in Eindri-home homes.
Its primary file header must state that the file is main-authoritative, read-only in Eindri-home homes, must not be edited there, and that new Allfather-preference discoveries are routed to the main Brokk through marked status or a document pointer.
Every propagation point converges the Eindri-home copy to the primary bytes; when the primary file is absent, any existing Eindri-home copy is quarantined and removed so absence converges too.
The helper rejects unsafe directories, symlinked or nonordinary source or destination artifacts, and hardlinked destination files.
Between propagation runs, the Eindri-home copy is filesystem read-only; the helper may make its owned destination writable only around a guarded update and restores read-only mode on success, unchanged bytes, and recoverable failure paths.
Before replacing divergent Eindri-home bytes, the helper hash-compares source and destination, quarantines the Eindri-home-local version to a collision-safe private dated sibling file, and emits a `EINDRI_HOME_SYNC:` diagnostic naming the home and quarantine artifact.
Never copy any Eindri-home `data/Allfather-shared.md` back into the primary.
Keep each home's `data/Allfather.md` domain-local.
After first propagation to an existing home, trim that home's local `data/Allfather.md` by hand to domain-specific content plus pointers to `data/Allfather-shared.md`; do not automate or silently delete private content.
Keep every `data/learnings.md` fully local by Allfather decision; route fleet-general machinery facts into tracked documentation through the normal Brokk repo path rather than inventing shared learnings propagation.
No AGENTS.md reread nudge is needed at spawn or respawn because the agent reads instructions fresh on launch; only the bootstrap sweep's running-home instruction-surface advance needs that AGENTS.md re-read.
Bootstrap reports successful AGENTS.md re-read sends as `BOOTSTRAP_INFO:` and only emits `NUDGE_EINDRI_HOMES:` when that send fails and needs retry.
A separate, literal-content config reread is required whenever inherited `config/*` material changes under an already-running Eindri-home.
For a local home, after each successful allowlisted config write, both the locked bootstrap convergence path and mid-session `bin/backend/fm-config-push.sh` use the shared propagation report to build one per-home generation-specific private instruction file from the validated destination post-write bytes for only the allowlisted config items that actually changed for that home (`config/crew-dispatch.json`, `config/eindri-harness`, `config/backlog-backend`, `config/backend`, `config/herdr-presentation-spaces`, `config/startup-memory-budget`), in deterministic allowlist order.
Each changed path is printed with clear begin/end delimiters and the destination file's full exact new bytes unparsed, or the explicit token `ABSENT` when propagation removed the destination copy.
The instruction uses only minimal framing that these are defaults/rules and do not remove judgment; it never includes SHA values, selected profiles, parsed summaries, or any other generated interpretation.
`data/Allfather-shared.md` is not a config file and is never inlined into this instruction file or message.
Homes whose allowlisted config files were all unchanged receive no config-reread message when no retry is pending.
Different homes may receive different changed-file sets based on their pre-push destination bytes.
Delivery uses the existing routed Eindri-home path (`brokk-send`) with only a single-line `CONFIG_REREAD: <absolute generation-specific instruction path>` pointer; a failed instruction publication retains the generated exact bytes in a bounded private retry queue when possible, legacy retry reports remain recoverable, a failed publication or retry-marker write retains the exact generation until it can be delivered, a failed send records a per-generation durable retry marker when possible, and all failures surface a concrete `CONFIG_REREAD:` diagnostic without claiming the live agent already re-read the values.
The propagation, generation publication, and pointer-delivery sequence holds one per-home inheritance lock, so concurrent mid-session pushes cannot deliver an older generation after a newer one.
A newly launched or relaunched Eindri-home already reads its files at launch, so its pending config-reread generations are discarded or quarantined after cleanup failure and it needs no redundant live-agent config nudge unless propagation changes files after launch.
Quarantined pre-relaunch generations are retained in bounded private history, and cleanup skips creating an empty quarantine generation.
Successfully delivered generations are retained only within a bounded per-home state history, while pending generations remain until delivery succeeds or a launch supersedes them.
A remote home receives the same allowlisted bytes through `brokk-remote-inherit.sh` and gets one marked re-read instruction after a changed transfer.
The parent records that nudge before delivery, retains it after a failed send, and retries the exact same route during locked bootstrap convergence.
It does not receive a pointer to a primary-local generation path that cannot exist on that host.
These config values remain defaults and rules only; they must not harden `brokk-spawn` to reject a deliberate runtime choice that differs from the configured defaults.
For already-live eindri-homes, use `bin/backend/fm-config-push.sh` to push a mid-session inherited local-material change without running the tracked-file fast-forward.
It uses the same live-home discovery and propagation helper as bootstrap, reports each item as `pushed`, `unchanged`, `skipped`, or `error`, and follows the config-reread contract above for changed or pending generations.
`bin/backend/fm-home-seed.sh` refuses to copy a missing or placeholder charter.

Direct seed without a preexisting brief requires `BROKK_EINDRI_HOME_CHARTER`.
Run `bin/backend/fm-home-seed.sh validate` when checking registry integrity; its header owns the complete validation and refusal mechanics.

Seeding is transactional.
If validation, cloning, no-mistakes initialization, or registry update fails, generated briefs, new homes, new project clones, and registry edits are rolled back.

Eindri-home project lists may include `no-mistakes` and `direct-PR` projects only.
`local-only` projects stay with the main Brokk.
For `no-mistakes` projects, seeding initializes only projects newly cloned into a Eindri-home home and refuses to mutate a preexisting clone that is not already initialized.

## Record intake for an existing or inherited domain

Classify the domain before seeding, because this step applies to only one of the two cases.
A greenfield domain has no delivered domain work yet: nothing already shipped in its projects, no live deployment, and no predecessor records to import.
Seed a greenfield domain normally; there is nothing to reconcile and this section adds no work to it.
An existing or inherited domain is any domain whose product is already in development, and any predecessor's domain a new mate takes over, including a consolidation after a retirement.
Both of those cases require record intake before the new mate acts on any inherited plan.

For an existing or inherited domain, the creating agent must:

1. Reconcile every inherited plan against the domain's authoritative shipped state, which is `origin/main` for each relevant project plus the live deployment.
   A fetched clone of each relevant project is a precondition of that reconciliation, so wire the home to its projects before reconciling rather than on first task.
   The imported backlog, the predecessor's own notes, instruction-surface prose, and an absent or unfetched local view are all inadmissible as shipped-state evidence.
2. Seed the new home with only genuinely open work plus the domain's durable knowledge, meaning the learnings, decisions, and delivery posture that are still live.
3. Never inherit a plan backlog blind.
   A plan row whose work is already shipped is dropped, or recorded as done with the merged evidence that settles it, and is never carried forward as open.

A live backlog keeps only the configured recent Done entries by design, so an inherited queue structurally over-represents plans and under-represents deliveries.
Treat an inherited queue that carries plans with no matching delivery record as unreconciled rather than as open work, and record whatever could not be reconciled as an explicit residual-uncertainty list in the new home rather than leaving that gap silent.

## Backlog handoff

Apply `AGENTS.md` section 10's work-items-only backlog contract before creation or handoff.
When a Eindri-home is created for a domain, existing main-backlog items that fall under its scope should become its work instead of staying stranded in the main backlog.
Scope-matching is Brokk's judgment against the Eindri-home's natural-language scope, not a keyword rule.
Read `data/backlog.md`, pick queued items that fit the new scope, and move them with:

```sh
bin/backend/fm-backlog-handoff.sh <Eindri-home-id> <item-key>...
```

After seeding, run this handoff for the new Eindri-home's in-scope queued items.
For an existing or inherited domain, complete record intake first so no already-shipped plan row is handed off as open work.
For a local route, the helper resolves and validates the Eindri-home home from `data/eindri-homes.md`, then delegates the item move to `tasks-axi mv` (the single owner of the backlog format), which moves each named item - and a whole connected set, blocker plus dependents, atomically - from the main `data/backlog.md` into the Eindri-home home's `data/backlog.md`.
For a remote route, the same helper first moves the dependency-closed set atomically from the main backlog into `data/handoff/<id>.outbox.md`, then transfers that backlog-format outbox through `brokk-on.sh` and lets the remote home's `brokk-backlog-receive.sh` move every not-already-present key under the destination lock.
After a new local placement or a remote outbox receipt becomes durable, the helper sends one marked routed-work instruction through the receiving Eindri-home's recorded endpoint; missing or failed delivery makes the command fail loudly with the moved work intact, and the same handoff command retries known-undelivered wake intent without moving an already-present item again.
An unresolved delivery attempt is never blindly resent.
For a remote route, the outbox remains until both backlog receipt and receiver wake are confirmed; `--resume-pending` retries unfinished outboxes, while the script header owns its stable wake-correlation recovery state.
There is no two-phase handoff journal and no tasks-axi release beyond the already-required atomic `mv` capability.
Bootstrap retries pending outboxes when mutation is authorized and emits `EINDRI_HOME_HANDOFF:` for any that remain.
This delegated route remains required when `config/backlog-backend=manual`, which controls only routine Brokk backlog edits.
It moves each queued item's whole block - the `- [ ] <id> ...` header plus every following two-or-more-space-indented body line and blank separator, up to the next item or column-0 section heading - byte-exact under the same section, treating an indented `## ...` line as body rather than a section boundary, so neither the header nor its body is duplicated or orphaned.
It refuses a selected item with a single-space or tab-indented continuation rather than risk leaving content orphaned in the main backlog.
It accepts in-scope `## Queued` entries only and refuses `## In flight` and historical `## Done` entries.
Done records stay with their home for pruning or archiving.
It is idempotent; an item already in the Eindri-home backlog is skipped.
After a successful move it warns for any moved key that still owes a public relay reply bound to `main/<key>`, because that binding no longer names the home owning the work; rebind the commitment to `Eindri-home:<id>` through the `fmx-respond` promised-final procedure, which owns those commands.
That same rule governs routing generally: a Relay-linked request whose work goes to a Eindri-home cannot use the home-local mention link at all and needs a promised-final commitment bound to that Eindri-home's home.
It refuses any destination that is not a genuine seeded Brokk home with safe operational directories and a matching `.brokk-Eindri-home-home` marker, so a move can never land in a project.
Do not hand off `local-only` items.

## Recovery

For local `kind=Eindri-home` meta with no window, treat the Eindri-home as a dead persistent direct report and respawn it with:

```sh
bin/agents/einherjar-spawn.sh <id> --Eindri-home
```

Use the recorded `home=` in meta.
If meta is missing but `data/eindri-homes.md` still registers the Eindri-home, respawn from the registry entry and its persistent home.
For a remote route, the same command probes and relaunches only on the configured host.
An SSH transport failure or unreadable remote endpoint remains unknown and must be reconciled on that host; never launch a local replacement.
`stuck-Eindri-recovery`'s remote-Eindri-home note owns why the endpoint-dead and send-failed verdicts that seem to justify this are themselves unreliable.
Respawn re-resolves the Eindri-home harness from current config, uses the same guarded pre-launch sync, and re-propagates inherited local material, so recovered eindri-homes converge inherited config items and shared Allfather preferences whenever their home validates; tracked-file sync remains guarded separately.
If the Eindri-home is already running and only inherited local material changed, prefer `bin/backend/fm-config-push.sh` over respawning.
To move a live LOCAL Eindri-home onto a newly pinned harness, model, or effort without a full recovery, set `config/Eindri-home-harness` and then relaunch it with `bin/backend/fm-control.sh <id> relaunch`, which re-resolves that pin, stops the agent, and launches the replacement in the same home ([`docs/agent-control.md`](../../../docs/agent-control.md)).
That plane refuses a remotely placed Eindri-home by name, because its agent runs on another host where none of the plane's postconditions can be read; use the remote route's own relaunch path for those.

Do not reconstruct a Eindri-home's whole tree from the main home.
The main Brokk reconciles only direct reports.
Each Eindri-home is a Brokk in its own home, so it runs recovery on startup and reconciles its own Eindri.
A Eindri-home's recovery reconciles only work that is already its own and then idles.
It never initiates a survey or audit during recovery.

## Retirement and teardown

A Eindri-home is persistent by default.
An empty queue is healthy and does not trigger teardown.
Run `bin/backend/fm-teardown.sh <id>` for `kind=Eindri-home` only when the Allfather or main Brokk explicitly decides to retire that persistent Eindri-home.

The safety check is the Eindri-home's own home.
Teardown refuses while its `state/*.meta` contains in-flight work.
A remote route delegates the same guard to its configured host and additionally refuses while the primary has a pending handoff outbox or unresolved routed reply.
SSH exit 255 preserves the route and local records because remote completion is unknown.
When safe, teardown kills the direct endpoint, removes the `data/eindri-homes.md` route, clears the main home metadata, and removes the retired Eindri-home home.
Removing a leased home releases its durable Yggdrasil lease via `Yggdrasil return`, so the pool slot is freed for reuse rather than left leased forever.
A plain-clone home with no pool slot is simply removed.
If `Yggdrasil return` fails for a leased home, teardown stops with state intact rather than raw-removing the directory and hiding a held lease.
Before either return or direct removal, teardown asks the target home's process-event runner to retire its registrations and physically owned machine-wide claims through the safe generation-bound path.
It refuses retirement while that cleanup is uncertain or unavailable, preserving the home and retirement records for a later retry.
Raw deletion is unsupported because a blocking process-event child can outlive its home.

With `--force`, teardown is the explicit discard path.
It kills child windows, discards child work and state inside the Eindri-home home, removes the route, releases the lease, and removes the retired Eindri-home home.
If forced teardown contends with a fresh task publication in any affected home, one command refuses without publishing or removing task state; treat that refusal as terminal and inspect the other operation before retrying.
Relaunch and non-forced teardown remain outside that serialization.
Never use `--force` unless the Allfather explicitly said to discard the work.

## Fleet preferences

Fleet-wide per-user settings live in `data/fleet.md` (gitignored), one
`key: value` per line. `bin/fleet/fleet-apply.sh` writes each into THIS home and every
registered home's gitignored `state/` (for `ro`: `state/ro`), and
`bin/agents/brokk-update.sh` re-applies them on every sweep — so one fleet setting
reaches every home without dirtying any tracked tree. Remote routes are reported,
not written. Keys: `ro: on | off` (Ró calm presentation).

## Dispatch (full chain)

Seating a worker is a chain, not a guess: role → **`bin/model/model-resolve.sh`** →
harness rule (local→pi, online→opencode) → **`bin/seat/herdr-run.sh eindri`** (pane)
→ **`bin/model/local-model-lock.sh`** → A2A register. Read
`assets/dispatch.md` before dispatching, and never guess a model.

## Tools this skill drives (in `bin/`)

Use these — never hand-run herdr/tmux:

```
tools[6]{tool,plane}:
  "bin/agents/eindri-start.sh \"<task>\" [--role] [--model] [--pane|--tab|--space]","one command: role -> model-resolve -> seat -> serve"
  "bin/seat/herdr-run.sh eindri [--model] <role> -- \"<task>\"","the seat engine (pane/tab/space)"
  "bin/agents/eindri-send.sh <agent> \"<text>\"","DATA plane — talk to a running Eindri"
  "bin/agents/eindri-control.sh interrupt|exit|read <agent>","CONTROL plane — allowlisted lifecycle"
  "bin/agents/einherjar-spawn.sh <id> --Eindri-home","launch a persistent home (recovery/retire above)"
  "bin/model/model-resolve.sh · bin/model/local-model-lock.sh","model choice + one-local-at-a-time"
```

## Assets

```
assets[1]{path,holds}:
  "assets/control-plane.md","agent lifecycle control plane (from the upstream distro): DATA plane (conversational send) vs CONTROL plane (allowlisted verbs interrupt/exit/relaunch), per-harness mechanics, per-backend capability"
```

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
