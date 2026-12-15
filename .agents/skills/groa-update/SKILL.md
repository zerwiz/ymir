---
name: groa-update
description: >-
  Self-update a running Brokk and its eindri-homes to the latest from origin,
  through Gróa the updater shaman. Use when the Allfather invokes /updateymir
  (e.g. "/updateymir", "update Brokk", "pull the latest Brokk").
  Fast-forwards this Brokk repo's default branch and every local or remote
  Eindri-home through its guarded update path (never forced, never disruptive),
  then re-reads AGENTS.md and nudges each updated Eindri-home to do the same, so
  the whole tree runs the latest bin/ and instructions.
user-invocable: true
metadata:
  internal: true
---

# Gróa — updateymir

**Gróa** is the updater shaman — the *völva* who renews the tree. Brokk runs
her; **Galdr** owns the assets she must be reflected in when the instruction
surface moves; this skill is her door.

Self-update Brokk in place.
Brokk is its own repo, behind the same no-mistakes gate as any project, so new tracked material (`AGENTS.md`, `bin/`, `.agents/skills/`, and public `skills/`) reaches `main` and then sits there until each running Brokk pulls it.
Only `AGENTS.md`, `bin/`, and `.agents/skills/` are a running Brokk instruction surface; public `skills/` is installer-facing and is not loaded by Brokk.
This skill performs that pull for the running main Brokk and every Eindri-home, without disturbing any in-flight work.

The update is **fast-forward only** — the same sanctioned self-write as the fleet sync Brokk already runs.
For a remote route, it updates the configured Brokk code root on that host from its own origin, then guardedly fast-forwards the persistent home to that code-root commit.
It never forces, never creates a merge commit, never stashes, and advances a target only on a clean fast-forward; anything dirty, diverged, offline, or on the wrong branch is skipped and reported.
A tracked-files fast-forward leaves the gitignored operational dirs (data/, state/, config/, projects/, .no-mistakes/) untouched, so a Eindri-home's in-flight work is never disrupted.
This touches only the Brokk repo and its own worktrees, never anything under `projects/`.

> `bin/agents/brokk-update.sh` is a back-compat alias; the updater is `bin/agents/groa-update.sh`.

## What it does

1. **Run the updater (Gróa):**
   ```sh
   bin/agents/groa-update.sh
   ```
   She fast-forwards this Brokk repo's default branch from origin, then updates every registered local or remote Eindri-home home through its placement-specific guarded path.
   She prints a `groa[1]` header, one status row per target (`updated` / `current` / `skipped: <reason>`), then the action lines:
   - `reread-Brokk: yes|no`
   - `galdr-reread: yes|no` — whether the instruction surface moved and Galdr's owning assets must be refreshed
   - `nudge-eindri-homes: <id> ...|none`

   A home or pin left where it stood is named near the end: `groa-update: held — not renewed: <target>: <why>`.
   Any exit but 0 ends with `groa-update: exit N — <why>`. Report those words, never the number alone.

2. **Re-read AGENTS.md if your own instructions changed.**
   When `reread-Brokk: yes`, the tracked instruction surface (`AGENTS.md`, `bin/`, or `.agents/skills/`) just advanced under you.
   **Read `AGENTS.md` now** (CLAUDE.md is a real `@AGENTS.md` pointer to it) to refresh your operating instructions before doing anything else.
   When `galdr-reread: yes`, reflect the change in the owning Galdr asset in the same pass (the code/plan/asset agreement law).
   When both say `no`, nothing changed for you — skip the re-read.

3. **Nudge each updated live Eindri-home.**
   For every target on the `nudge-eindri-homes:` line (do nothing when it says `none`), send a one-line re-read nudge:
   ```sh
   BROKK_HOME=<this-Brokk-home> bin/agents/brokk-send.sh <id> 'Brokk was updated to the latest — please re-read your AGENTS.md to pick up the new instructions.'
   ```
   Include `BROKK_HOME=<this-Brokk-home>` unless `BROKK_HOME` is already set to the active Brokk home.
   This is a gentle steer, not an interruption.

4. **Report to the Allfather in plain outcomes.**
   Summarize what landed without internal vocabulary: which parts of the fleet are now on the latest, and which were left as-is and why.
   Surface any skipped target whose reason needs the Allfather's attention (a home with un-landed changes, local edits).

5. **Re-check where the apps live — an update can move the shape.**
   `bin/desktop/app-lib.sh` resolves a surface in a clone (`apps/<surface>`) or in a
   package (`node_modules/@zerwiz/<package>`); `bin/desktop/smidja-lib.sh` and
   `bin/desktop/electron-lib.sh` do the same for the smithy and a shell's runtime. After a
   fast-forward, run `bin/bridge/ymir-plan.sh --phase 5` — if a surface that stood
   installed now reads `BLOCKED`, the layout assumption moved and the resolver
   needs the new shape. A long update should also say so: `style_patience` from
   `bin/desktop/ymir-style.sh` opens the slow part in the house's own voice.

5. **Read the plan after an update — the new version may expect more of this host.**
   A tracked change can add a step, a root, or a setting the running machine has not
   met yet. After a fast-forward that moved the instruction surface, ask what the
   new code expects:
   ```sh
   bin/bridge/ymir-plan.sh --blocked     # what the new version cannot do yet, and why
   bin/bridge/ymir-plan.sh               # the whole plan: DO · SKIP · INFO · BLOCKED · CONSENT
   ```
   A `DO` row means the update wrote code this host has not yet applied — run
   `bin/engine/ymir-install.sh` when the Allfather wants it applied. A `BLOCKED` row is a
   fact to report, never a failure to hide. The plan is computed from this host, so
   it never drifts behind the code the way a recited list does.

   The **roots law** is the one to watch across an update: the package is the code
   that runs the programs; the operator's info, documents, state, settings and
   credentials live in the home they chose (`bin/vault/hoard-lib.sh` resolves it). If the
   plan's `purity` row reports anything of the operator's inside the code tree,
   that is drift the update should have carried out — name it to the Allfather.
   Owning asset: `.agents/skills/galdr-ymirsystem/assets/installation.md`.

## Updating Ymir on npm — the other half of renewing

Gróa fast-forwards the **tree**; the published **packages** need the same care, and
the traps here are quiet ones. In order:

```
npm_renewal[6]{step,how,why}:
  "1 choose the number","fetch the registry's latest FIRST (curl …/@zerwiz%2fymir, not memory) and bump one above it","the registry can be AHEAD of main when a publish went out from a branch — main said 0.1.18 while npm served 0.1.25"
  "2 land the bump by PR","branch → commit → gh pr create → merge; never push main (branch-guard refuses)","the delivery gate: a change leaves by PR, and the Allfather's approval is the merge"
  "3 publish","bin/forge/npm/npm-publish.sh — it opens the vault's door for the token","the token is in hodd/secrets/platform.env.age, never in ~/.npmrc (that one has been stale before)"
  "4 if it says the token is absent","ask the door by NAME, never by value","bin/vault/hodd.sh names secrets/platform.env lists the keys; if NPM_TOKEN is there the door is at fault: mend it, and never decrypt the vault to the terminal to look"
  "5 verify","fetch the VERSION document (…/@zerwiz/ymir/<version>) — it answers before the packument does","the registry lags for minutes; the packument can 404 while the version and tarball already resolve"
  "6 the four apps ride along","their pins move in the same release (hlidskjalf · odrerir · sessrumnir · smidja-factory)","the distro depends on them; a pin left behind keeps shipping the old app to every user"
```

**The traps, named — each one cost a night:**

- **A stale `latest` makes an install a silent no-op.** npm resolved a cached
  `latest`, saw the same version, printed *"changed 200 packages"* and left the old
  build in place. Publish and reinstall with **`@latest --prefer-online`**, and give
  a stuck machine **`npm cache clean --force`**. The CLI now *says* when it is out
  of date (once a day), so a stale install cannot hide.
- **npm gates install scripts.** Electron's postinstall never runs, so a fresh
  install has web surfaces and no windows; each shell needs `npm rebuild electron`
  (the installer's `step_desktop` does it, and `bin/desktop/electron-lib.sh` verifies).
- **A package that ships less than it needs is a fault in its own repo.** Declare
  `name`, `files` and the absence of `private` where the package lives — never
  rewrite a manifest at publish time (that is how `vite.config.ts` went missing and
  every panel died on `Unexpected token '<'`).

## The publish discipline — this cannot happen again

Tonight cost seven publishes in an hour, one version thrown away, and a tag left on a
build that did not carry the fix. Gróa holds four laws now:

```
publish_laws[4]{law,what_it_cost_us}:
  "ONE version per sitting, at most","npm accepted 0.1.32 and never created it (404) — rapid publishes read as abuse, and a dropped publish looks exactly like a successful one"
  "verify by the VERSION DOCUMENT","curl -s -o /dev/null -w '%{http_code}' …/@zerwiz/ymir/<version> — 200 or it did not happen; npm's success line is not evidence"
  "unpack the TARBALL before calling it released","npm pack <version> and read install.sh / README.md from it: 0.1.31 was tagged latest and did NOT carry the installer fix"
  "move the TAG, do not republish","npm dist-tag add @zerwiz/ymir@<good> latest — no new version, and every next install gets it"
```

**Why they are law:** the registry serves what was **published**, not what is on `main`.
A publish that appears to succeed may reach no user at all; every check above tests the
artefact — the only thing a user ever touches.

## Safety

- **Fast-forward only.** Dirty, diverged, offline, or non-default-branch targets are skipped and reported, never forced or stashed. Nothing with unlanded work is ever discarded.
- **Only the Brokk repo and its worktrees** are touched, never `projects/`.
- **Eindri-homes are never disrupted** — a tracked-files fast-forward only when safe, plus a gentle re-read nudge when it changed.
- **When something is broken rather than outdated**, that is Eir's work, not Gróa's: `bin/agents/eir-doctor.sh` diagnoses and mends.


## Planned — the fleet room (Gladsheim) and how Gróa will mend it forward

**Status: planned, not yet shipped (2026-10-12).** When the room lands, an existing home
must heal forward into it **without a hand on the box** — which is Gróa's whole job:

```
groa does   fast-forward || then bin/engine/ymir-migrate.sh apply
new piece   .agents/migrations/0008-room  (versioned, idempotent — a no-op if already seated)
then        bin/fleet/fleet-ensure.sh ensure   (the engine role on the heart, the client on seats)
then        report, so a broken room is named rather than silently absent
```

**The rule Gróa must keep:** the migration is **idempotent** (re-running it changes nothing)
and **role-aware** (engine on the heart, client on the seats) — a seat that runs the
migration must never raise a second homeserver. And the report must say the room's state
plainly, because *a feature a user cannot get by updating is not shipped.*

### The two shapes, and the update must know which it is in

An update runs on **both kinds of machine** — a lone box and a fleet seat — and must do the
right thing on each:

```
  single machine  →  the migration seats the engine + client here
  a fleet seat    →  the migration seats the CLIENT only; the engine belongs to the HEART
  the heart       →  the migration (re)asserts the engine role here
```

**Never** does a plain seat raise a second homeserver, and **never** does the migration
fail on a machine it does not apply to — it **skips cleanly and says so** (the platform-layer
law: a layer gated on its host reports a clean skip elsewhere, never a false failure).

**See:** plan 75 Part 9 (the shipping law) and Part 11 (the fleet shape) · ticket ymir/57.

**One resolver, never a private check.** The answer to "which shape am I?" already ships:
**`bin/fleet/topology.sh`** reports `shape` (`single` | `fleet`), `roles`, `heart`, and
`link` (`standalone` | `attached` | `detached` | `offline`) from ONE registry, and degrades
cleanly to `single`/`standalone` on a box with no registry. Every shape‑dependent step —
this one included — **asks it**, and none re‑derives the shape by hand (plan 76, the shape
law; Rule 07's reason applied to topology).

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-11-12** — Plan 278: an update finishes the installs. After the Eir check Gróa runs
  `bin/agents/eir-doctor.sh fix --safe`, which mends only the surfaces `config/surfaces.yaml` calls `safe`, then
  checks again. Her last line is the verdict: `groa-update: whole — every surface answers`, or
  `groa-update: NOT whole — owed: …` with each surface's exact command; a step stopped at its limit counts as a
  failure. Exit 4 means the code and the seat moved but surfaces are owed; 1 still means the seat could not be
  seated. A surface listed in `$YMIR_HOME/config/owed-accepted.txt` is named but does not fail the update. A new
  owed set writes one report to `state/groa/faults/` (the brief for plan 275's one smith). The helper is
  `bin/agents/groa-verdict-lib.sh`; the how-to is `docs/features/an-update-finishes-the-installs.md`.
- **2026-12-12** — Eindri `wave1-1-8-groa-reason`: the run step says Gróa now names a held target and the reason for
  any exit but 0, so an agent reports the reason (plan 350-a, build queue 1.8).
- **2026-12-14** — kvasir (secrets-door-no-print, P-0105): the secrets door prints no value; the old `emit` to stdout commands here were replaced. Source: the errand brief and its pull request.
