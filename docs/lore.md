# YMIR — The Lore

> The system carries Norse names not as decoration but as **load-bearing allegory** — every name is chosen because the myth already explains the machine's job. The visual language is the same rule made visible: **carved, not skinned**. ([`docs/design.md`](design.md))

---

## I. The Creation: Ymir, the Primordial Giant

In the old tale, there was nothing before the worlds but cold mist and embers of fire.
From their meeting in the Void — **Ginnungagap** — came the first being: the giant
**Ymir (Aurgelmir)**, the ancestor of everything. The gods slew him and made the
world from his body: flesh became the earth, blood the seas, bones the mountains,
hair the forests, skull the sky.

That is what this platform is. **Ymir** is the substrate — a single machine, a single
repo — the primordial body from which every realm of work is carved. Every service,
every repo, every tool this fleet ships is shaped from Ymir's frame and lives on it.

It is also the reason the UI looks the way it does. Nothing is painted onto Ymir;
everything is cut **from** him — chiseled bevels, hammered steel surfaces, runes
cut into obsidian. The design does not decorate the system; it exposes its bones.

---

## II. The Builders: Brokk and Eitri (Eindri)

After the world was made, the gods needed smiths. Two dwarf brothers are the
greatest craftsmen in the myths:

- **Brokk** works the **bellows** — he drives the forge, keeps the fire fed, drives
  the work to completion even when he's bitten on the hand.
- **Eitri** (our **Eindri**) works the **craft** — the hands that shape the metal.

Together they out-forged the sons of Ivaldi and produced the Aesir's finest
treasures — chief among them **Mjölnir**, the hammer that returns to the hand.

That is the agent fleet:

- **Brokk** is the primary agent — the one who keeps the forge hot, drives each
  task to a tangible artifact, and works through anything.
- **Eindri** workers are the delegated hands — isolated smiths struck off in
  **Utgard** sandboxes so a single bad casting never shatters the forge.

Behind them stands a third worker of the same fabric: **Völundr**, the master of
the smiths (see §IV). He is not the hands or the bellows — he is the
**eye that remembers**, and the will that decides which smith takes which metal.

---

## III. The World Tree and the Realms

The worlds are not separate — they hang in one tree, **Yggdrasil**, connected,
holding each other up. Same here: worktrees (*branches*) hold parallel effort
without collision, and every realm routes through the same trunk.

The nine worlds of the myth map onto Ymir's spaces:

| Realm of the myth | What it is in Ymir |
|---|---|
| **Svartalfaheim / Niðavellir** — the dwarf-halls under the earth | tenant workspaces — the shop floors |
| **Midgard** — the world of humans, middle, shared | cross-tenant shared assets & repos |
| **Utgard (Jötunheim)** — outside the wall, where giants dwell | the sandbox barrier — untrusted code runs *there*, never in the halls |
| **Yggdrasil** — the tree that binds all realms | git worktree isolation, zero-collision parallel edits |
| **Mimirsbrunn** — the well at the root of the tree | the engram memory engine — Völundr's and the platform's long-term memory |

### The Seven Gates

Ymir Rut, the long-form building plan ([`docs/ymir-rut.md`](ymir-rut.md)), is the
story of **seven interlocked daemons** standing at the gates of the tree — each a
myth-made-module:

| Gate | Daemon | Job |
|---|---|---|
| **Bifrost** | ingress gateway | the burning bridge — every crossing into Ymir passes over it |
| **Hlidskjalf** | control plane | the Allfather's high seat — the view of every realm |
| **Svartalfaheim** | tenant realms | the isolated dwarf-halls — `sandbox_isolated`, nothing bleeds between halls |
| **Brokk** | agent workers | the forge itself — autonomous workers that build, audit, transform |
| **Utgard** | ephemeral sandboxes | the walled realm — `docker_ephemeral`, sealed and destroyed after each task |
| **Yggdrasil** | worktree manager | the tree — `.yggdrasil` branches hold parallel work without collision |
| **Ratatoskr** | event bus / A2A backbone | the messenger — carries every word between all gates |

**The locker and the box.** Útgarðr has two shapes. The *locker* (`utgard run`) runs one untrusted command in a
sealed container for thirty seconds and throws it away. The **box** (`utgard box`) is a whole computer for one run:
its own root, its own copy of the work, its own tools, its own address and its own vanishing point — and nothing of
ours inside it. The box holds no secret; the door outside keeps the model credential and adds it to the way out. A
box is ephemeral by law: labelled, timed, and reclaimed — and a host that is not ours is left exactly as it was
found (the feature page: `docs/features/utgard-boxes.md`).

---

## IV. The Well: Mimirsbrunn, Mimir, and Völundr

At the root of Yggdrasil lies **Mimirsbrunn**, the well of wisdom. **Mimir**
guards it; whoever drinks its water receives the memory of all things. Even the Allfather
paid an eye for a single drink.

In Ymir, the water is **engram** — an open-source cognitive memory library
(single-file SQLite + vector + full-text + local embeddings). The well is named
**Mimirsbrunn**. The one who speaks from the well — the oracle that answers what
we remember about a project before we act — is **Völundr**.

- Every meaningful action is **observed** into the well (`POST /observe`).
- Before any orchestration, the fleet **recalls** (`GET /recall`) what the well
  remembers about this project.
- The ledger of the gods is written in runes, not ink — every action is inscribed
  into **Runes**, the append-only audit ledger. A rune that is carved cannot be
  un-carved.

**Völundr's charge.** He does not act on faith. Before he dispatches a single
smith he drinks from the well (recalls what this project has taught before) and
then he passes every plan through **the veil** — the anti-hallucination gate —
asking, *is this grounded in what the well holds, or is it spun from air?* Only
what passes is forged.

**Rule of the well:** memory is always a *boost, never a blocker* — a dry well
fires cold, but never stops the forge.

---

## V. The Artifacts

The smiths forged the gods' weapons; the system ships the same by analogy:

- **Gungnir** — the Allfather's spear, which never misses its mark. The **skill
  synthesis engine**: a skill is forged, validated in Utgard, then it hits its
  target every time.
- **Mjölnir** — the hammer that returns. The **issue→PR pipeline**: it strikes,
  and it comes back with a pull request in hand.
- **Bifrost** — the burning rainbow bridge to Asgard. The **gateway / reverse
  proxy**: every ingress crosses it.
- **Heimdall** — the watchman who stands at Bifrost. **OAuth/security guard**:
  nothing crosses the bridge unvouched — and the one who *signs every agent's
  rune of introduction*, so no forged identity crosses either.
- **Gjallarhorn** — Heimdall's horn. The **Cloudflare tunnel**: outbound signal
  carrying Ymir to the world.
- **Hlidskjalf** — the Allfather's high seat, from which he sees all the realms. The
  **dashboard**: the sovereign's view of the whole fleet — fleet graph, the A2A
  task stream, the well, the Runes, the reviews.
- **Skrymir** — the hulking giant who once tricked Thor himself. The **web file
  browser**: the huge hand reaching into the halls, deceptively silent.
- **Ratatoskr** — the squirrel who runs the length of Yggdrasil, carrying
  messages between the worlds. The **A2A 1.0 collaboration backbone**
  (see §V.b below): every agent carries a **rune of introduction** — an Agent
  Card naming its skills and its address, signed by Heimdall — and every task it
  passes along the tree follows the old law of the messenger: state is announced,
  work is tracked, gossip is endless and fast. Redis is the squirrel's nest; the
  A2A task model is the word it carries.
- **Hermóðr** — the messenger god who traveled to Hel and back, crossing realms
  to retrieve what was lost. The **MCP/A2A composition**: the bridge pattern where
  the orchestrator delegates via A2A 1.0 horizontally, and specialists access
  tools vertically via MCP. Composes two validated OSS standards so agents can
  delegate horizontally while accessing tools vertically.
- **Valhalla** — the hall of the slain, where heroes are gathered and watched. The
  **process health monitor**: PM2/Docker keeps every process's soul alive and watched.
- **Þjazi** — the experimental terminal backend that drives sub-agent panes.
  Native per-pane agent state and push events; protocol 14+ required;
  0.7.1/0.7.3/0.7.4/0.7.5/0.8.0 floors; presentation spaces on 0.8.0+. Þjazi
  provides the terminal session while Yggdrasil continues to provide task
  worktrees. When the Allfather spawns a sub-agent, Þjazi opens a visible terminal
  pane pointing to the Yggdrasil worktree, enabling real-time observation of the
  agent's typing, CLI execution, and test runs.

### V.b. The Runes of Introduction (Ratatoskr's law)

Every agent that joins the tree publishes a **rune of introduction** — its Agent
Card at `/.well-known/agent-card.json`: what it can do, how to reach it, and what
proof it carries. Discovery is by **capability, never by guessing an address**.
Heimdall signs the rune (JWS) so no agent can claim another's name. The message
law is simple, and unbroken:

1. Every message has a **task state** — submitted, working, done, failed — which
   is *announced*, never whispered.
2. Terminal states cannot be restarted; retries are the sender's duty.
3. Every word spoken between realms is **observed into the well and carved into
   Runes** — the squirrel gossips, but the ledger remembers.

---

## VI. The Houses

The fleet **works for houses** — distinct brands under which the work is
published. Each house is a venture owned by WayOf, and each carries a piece of
the myth that names it — and a **seal**, the house accent cut into the rune it
wears on tags and marks (design.md §2.2).

| House | Name-sake | Seal | What the house does today |
|---|---|---|---|
| **Ymir Labs** | the primordial giant; the frame of the world | forge bronze `#c9973f` | the platform itself: Ymir OS, Hlidskjalf, the agent fleet, Mimirsbrunn — the body everything else is carved from |
| **Brokk Forge** | the bellows-smith who drove the forging of Mjölnir | forge amber `#f59e0b` | engineering & build tooling: WayOf Command/Runecode, softwerefactory, wayofmono, the smidja |
| **Runestone Labs** (short: **Runir**) | the runes carved once, that cannot be un-carved | rune crimson `#f43f5e` | records & compliance: `.compliance` gates, rune auditing, docs, runbooks, research |
| **Muninn Labs** | the raven *(memory)* that flew for the Allfather daily | raven steel `#96a0a8` | memory & knowledge: the house memory plane and its MCP door, Mimirsbrunn/engram, vector RAG |
| **Dvalin** | the dwarf smith of the finest crafted things | worn bone `#9a8f75` | crafted tools — Example4 (HVAC Pro), Linkable, Todo, Desk, Material Files |
| **Utgard Studios** | the realm where the giants work, outside the walls | jötun blood `#c2584a` | creative: WhyNot Productions (soul/growth media), AiPic (video), OpenChamber, sensual dojo, sensebit |
| **Askr** | the first man, shaped from an ash tree | ash green `#34d399` | human-centered products: Relocation Copilot, onboarding automation |
| **Mannheim** | *(holding — reserving a clan name with no myth yet)* | faint bone `#6b6250` | holding; allocated when a new venture claims it |

> Houses are **names in the mythos, not subsystems** — they are the ventures the
> fleet ships under, mapped per ENTRY-004. A house may be split or merged only by
> a new append-only entry, never silently.

---

## VII. The Forge-Master's Rule (open source first)

The dwarves are the greatest smiths in the myths — but even they do not hammer
every nail themselves. The finest tools are **borrowed anvils**: proven weapons
already forged by others, taken up and named into the myth rather than rebuilt
from raw ore.

So it is here. Ymir forges only what makes it Ymir — **the UI and UX
(Hlidskjalf), the agent runtime (Brokk, Eindri, Völundr), and the collaboration
(Ratatoskr)**. Everything beneath that is a validated open-source engine given a
Norse name and a Norn-carved shell:

| Borrowed anvil | Norse name |
|---|---|
| engram (`engdbram`) | **Mimirsbrunn** |
| Redis (queue under the A2A task model) | **Ratatoskr**'s nest |
| `a2aproject/a2a` + SDKs (A2A 1.0) | the **Ratatoskr** protocol |
| Traefik/Caddy | **Bifrost** |
| OAuth2-proxy/Authentik + JWS signing | **Heimdall** |
| cloudflared | **Gjallarhorn** |
| Docker (rootless, network-none) | **Utgard** |
| MinIO/FileBrowser | **Skrymir** |
| PM2/Docker | **Valhalla** |
| the upstream `firstmate` distro, `.compliance`, the **Smíðja visualizer** | the **library of the halls** — existing, adopted, not rebuilt |

The rule: *does a validated OSS project already do this?* If yes, name it and
use it. Only what differentiates Ymir is smithed in Ymir's own forge.

---

## VIII. The Reforging

The giant is first carved from **light metals** — TypeScript, Python, React, Vue —
the working metals the smiths are most keen-handed with, so the whole of Ymir can
be raised and proven end to end. That is the law of the build: **the stack stays
simple for the agents; the agents stay good at their stack.**

When the machine works — every realm turning, every gate answering — the forging
is not done; it is *re-forged*. The seven gates are re-hammered in **Rut-steel**
(Rust, NATS, gRPC, libgit2 — the target spec in `docs/ymir-rut.md`): heavier,
faster, quieter. Every module is re-floored one-for-one into its Rut crate —
**never redesigned, only re-forged.** The contract each gate keeps is the same;
only the metal changes.

---

## IX. The Frame (how to read this repo)

1. **Ymir** is the body — one repo, one machine, all realms carved from it.
2. **Yggdrasil** is the tree — worktrees and branches keep parallel work alive
   without collision.
3. **Svartalfaheim** holds the shop floors — never work outside your realm, a
   dwarf never meddles in another's hall.
4. **Mimirsbrunn** is the well — drink before you act, water it afterwards.
5. **Runes** are the ledger — a rune carved stays carved; every significant
   action is inscribed.
6. **Hermóðr** is the bridge — MCP/A2A composition: the orchestrator delegates
   via A2A 1.0 horizontally, specialists access tools vertically via MCP.
   Composes two validated OSS standards so agents can delegate horizontally
   while accessing tools vertically.
7. **Ratatoskr** is the messenger — every agent carries its rune of
   introduction, every word is task-tracked, observed, and carved.
8. **Völundr** is the eye — he drinks from the well before every dispatch and
   passes every plan through the veil.
9. **Houses** are the ventures — the fleet forges for them, and honors them with
   the names and seals they carry.
10. **The forge rule** — borrow the proven anvil, smith only what Ymir is
    (UI/UX, the runtime, the collaboration) — and when all of it works end to
    end, re-forge it in Rut steel.

*The giant is slain so the worlds may stand. The opposite is true here: Ymir
stands, and from it the worlds are carved — light metal first, Rut steel after.*
## X. The Skill Forge and the Borrowed Anvil (NEW)

The galdr chants that structure agent-tool interaction are not forged from raw ore —
they are **chiselled from proven patterns**, named into the myth and given a Norn-carved
shell. This is the Ymir way of the skill smith.

### The Three Levels of Skill Smithing

**Level 1 — The Borrowed Anvil**
Proven OSS projects already do the work. Ymir names them and gives them a Norse
identity, never rebuilding from raw ore.

| Borrowed anvil | Norse name | Domain |
|---|---|---|
| `engdbram` (PyPI `engdbram`, v2.2.1) | **Mimirsbrunn** | engram memory engine |
| Honcho (Plastic Labs, AGPL-3.0 server; on trial, plan 260) | **Sökkvabekkr** | the deeper well: conclusions derived from the well |
| Redis (queue under the A2A task model) | **Ratatoskr**'s nest | A2A task queue |
| `a2aproject/a2a` + SDKs (A2A 1.0) | the **Ratatoskr** protocol | agent↔agent horizontal delegation |
| Traefik/Caddy | **Bifrost** | gateway / reverse proxy |
| OAuth2-proxy/Authentik + JWS signing | **Heimdall** | auth / agent card signing |
| cloudflared | **Gjallarhorn** | outbound encrypted tunnel |
| Docker (rootless, network-none) | **Utgard** | ephemeral sandboxes |
| MinIO/FileBrowser | **Skrymir** | file browser |
| PM2/Docker | **Valhalla** | process health monitor |
| the upstream `firstmate` distro, `.compliance`, the **Smíðja visualizer** | the **library of the halls** | existing, adopted, not rebuilt |
| TOON (Token-Oriented Object Notation) | **Galdr** | token-efficient output format |
| principles.yaml (10 design principles) | the **runes of ergonomics** | CLI standards |

The rule: *does a validated OSS project already do this?* If yes, name it and use it.
Only what differentiates Ymir is smithed in Ymir's own forge.

**Level 2 — The Galdr Chant (new skills)**
When no validated OSS project exists, the galdr craftsperson writes a new skill
in the Ymir tradition — Norse-named, TOON-output, all 10 principles baked in.

The recent galdr family illustrates this:

- **`galdr`** — Agent experience incantation standards (renamed from `axi`, adapted TOON)
- **`tyr-check`** — Ymir Galdr compliance checker (renamed from `axi-compliance`)
- **`brokk-craft`** — generates new Galdr-compliant skills using TOON format (NEW)

Each carries the same 10 principles, each Norse-named, each adapted for Ymir's
architecture rather than copied wholesale.

**Level 3 — The Frame Integration**
New skills are not dropped into the repo — they are ** framed** into the Ymir
structure:

- Skill index: `.agents/skills/README.md` tracks every galdr skill
- Compliance gate: `tyr-check` runs on every new skill before merge
- Frame placement: skills live in `.agents/skills/<norse-name>/SKILL.md`
- Session integration: each skill declares its hook or skill-path in its frontmatter
- The frame remembers: every significant action is observed into Mimirsbrunn
  before the skill is considered "live"

Once all five gates pass, the skill is "forged" — it joins the library of the halls
and is available via `npx skills add <owner>/<repo> --skill <name>` or as a managed
plugin in `.config/opencode/plugins/`.

### The Aett of Skill Naming

Ymir skills follow an **aett** (Norse: "a family of eight") naming pattern:

| Aett name | Pattern | Example |
|---|---|---|
| **galdr-** | incantation / chant standards | `galdr`, `tyr-check`, `brokk-craft` |
| **mimir-** | memory / recall | (planned) |
| **yggd-** | tree / worktree | (planned) |
| **rat-** | messenger / A2A | `ratatoskr` (bus), `rat-***`-axi (community) |
| **heimd-** | gate / guard | (planned) |
| **bifr-** | bridge / gateway | (planned) |
| **val-** | hall / health | `valhalla` (process monitor) |
| **skyr-** | giant / file scope | `skrymir` (file browser) |

New skills are assigned to the aett that best matches their domain. The galdr aett
is the first tier: skills that structure agent-tool ergonomics and output format.

### The Forging Verification

Before a new galdr skill is considered forged, it must pass:

1. **TOON output test** — all stdout output uses TOON format, measured ~40% smaller
   than equivalent JSON across 3 sample outputs
2. **Principle compliance** — all 10 design principles assessed via `tyr-check`
3. **Norse name validity** — skill name follows the aett pattern, not a random label
4. **Frame integration** — SKILL.md placed in `.agents/skills/<name>/`, referenced in
   `.agents/skills/README.md`, daily briefing notes the new forge entry
5. **Mimirsbrunn observation** — the skill's creation is observed into the well
   (`POST /observe`) before it is deemed "live"

Once all five gates pass, the skill is "forged" — it joins the library of the halls
and is available via `npx skills add <owner>/<repo> --skill <name>` or as a managed
plugin in `.config/opencode/plugins/`.

---

## XI. Smíðja — the Smithy (the Software Factory)

Norse: **Smíðja** is the *smithy* — the workshop where the metal is actually worked.
Ymir's smiths (Brokk, the Eindri) are the hands; **Smíðja is the shop floor they work
on**: the repeatable engine that takes an errand, marshals a team of agents, runs them
through bounded phases, and returns a forged artifact.

It is **not** the house. **Brokk Forge** is the venture (the brand the engineering work
ships under); **Smíðja** is the machine inside it — *agents plus code*: deterministic
scripts own sequencing, retries and acceptance; coding agents work inside bounded
phases; typed JSON envelopes carry context between them; the whole run streams into a
trace so it can be watched and learned from. The old rule holds:

> *Agent proposes, code disposes.*

**Völundr** — Wayland the Smith, the craftiest smith in the Norse tales — is the master
who runs the shop floor. He is one figure with two duties, never two seats: he is the
eye by the well (Ymir-wide orchestration: recall, veil, dispatch) **and** Smíðja's own
orchestrator — the smith who reads the roster, sets the chain, and drives each phase to
its acceptance gate. He decides *what* is forged and *how* the smithy runs, because the
one who dispatches the smiths is the one who keeps the smithy.

| Aspect | Name | What it is |
|---|---|---|
| The workshop / engine | **Smíðja** | the smithy — rosters, phases, envelopes, retries, acceptance |
| The master smith | **Völundr** | the master of the smiths — he leads Smíðja and dispatches its smiths |
| The observation window | **Smíðja's eye** | the trace visualizer — runs, lanes, phases, decisions, stats |

### Naming rationale

- **Smíðja** was once floated as the *platform* name and set aside — the platform is
  and remains **Ymir** (the body); Smíðja is correctly scoped now to the *workshop*
  inside it. Nothing on the shop floor is the body; it is where the body is worked.
- **Völundr** is free of collisions and names precisely the orchestrating craftsman.
  It is the figure's one name everywhere: in OmniChat, in Smíðja's chat, and in the
  well's lore (the name was written *Kaia* before 2026-11-14; the appended section at
  the foot of this document records the change).

### The rule of the shop

1. Every errand enters as a **team** (roster), never a loose agent.
2. Work happens in **bounded phases**; a phase ends only at its acceptance gate.
3. Context crosses phases only in **typed envelopes** — never by guessing.
4. Every run is **observed** — the trace is the shop's memory (Mimirsbrunn) and its
   ledger (Runes). A run that is not watched cannot be trusted.
5. **The smithy is borrowed, not rebuilt** — Smíðja adopts the validated upstream
   engine and wears the Norse name, as every borrowed anvil in §VII does.

Smíðja can be watched *beside* Hlidskjalf, or from within it — the two seats of the
same Allfather: Hlidskjalf for the whole of Ymir, Smíðja for the work in the fire.

*The bellows feed the flame; the smith reads the metal; the shop remembers every blow.*

## XII. Smíðja's Eye — the trace visualizer (ports & how it is raised)

Smíðja's work is only as trustworthy as the sight of it. The observer (**Huginn**)
keeps the ledger; **Smíðja's eye** is the live trace UI — a Vue + Bun app that
polls the smithy's own SQLite trace and draws the run: sessions, phase lanes,
envelopes, gates and their evidence, decisions, stats, and Völundr's memory.

One trace, one face — plus an optional dev face:

| Face | Port | What it is |
|---|---|---|
| API + built UI | `127.0.0.1:8437` | Bun server, read-only over `smidja/smidja_data/smidja.db` (`bun:sqlite`); serves the built Vue `dist/` on the same port |
| Dev UI (optional) | `127.0.0.1:8438` | Vite dev server, only with `SMIDJA_VIZ_DEV=1`; proxies `/api` → `:8437` |

Open the visualizer at **`http://127.0.0.1:8437/`**.

- The trace DB is **repo-local**: `$YMIR_ROOT/smidja/smidja_data/smidja.db`.
  Any Smíðja run writes it; the Hlidskjalf gates (Sessions / Trace / Decisions /
  Stats) and this visualizer both read it.
- Ports are overridable: `SMIDJA_VIZ_API_PORT`, `SMIDJA_VIZ_UI_PORT`. The SPA's
  link uses `VITE_VISUALIZER_URL` (default `http://127.0.0.1:8437`).

### How it is raised

`scripts/start.sh` raises the whole seat in one command, and `scripts/stop.sh`
lowers it:

1. Hlidskjalf SPA — `:3888`
2. Hlidskjalf gate API — `:3889` (`apps/hlidskjalf/server`, reads the runtime)
3. Smíðja visualizer — `:8437` (`CMD_DB=<repo>/smidja/smidja_data/smidja.db`; API + built UI)
4. Nornir cron + Bifrost bridge

```bash
scripts/start.sh      # raise: SPA :3888 · gate API :3889 · visualizer :8437
scripts/stop.sh       # lower them all
```

The **Sessions** gate (Hlidskjalf) carries **Open visualizer**, which opens
`http://127.0.0.1:8437` in a new tab; it also has **Refresh**, and the app polls
`smidja.db` every five seconds so a newly-finished run appears on its own.
Hlidskjalf and the visualizer are two windows on the same smithy: the seat that
sees all of Ymir, and the eye on the work in the fire. Open them side by side.

*The seeress keeps the ledger; the eye keeps the fire in view.*

## XIII. The Seating (the Sága digest at session open)

When a harness opens inside Ymir, Brokk does not begin mid-thought. Before the
first word, the seat is taken and the realm is read aloud.

**Sága** the seeress speaks first. She is the order of the session open: she binds
the seat with **Gleipnir** so that one session, and only one, holds the reins; she
raises **Bifrost**, the bridge, so the voice reaches the models beyond the wall;
she wakes the **Nornir**, who set the day's schedule and keep it; and she recites
the state of the house — the lock, the waiting wakes, the fleet, the realm, the
Allfather's standing word. Only then does the first turn begin.

Her recitation is a **whisper, not a horn**. It is laid into Brokk's mind and not
onto the screen; a stranger watching the transcript sees only Brokk greet the
Allfather, and mistakes the silence for an empty seat. But the seat was taken: the
lock is bound, the bridge is up, and the Nornir are already at their loom. The
proof is not in what is shown; it is in what is running.

The harnesses differ in how they hear her. Some are asked politely and may tarry;
the stronger ones run her words unbidden, before the first question is even read.
Ymir prefers the latter wherever the metal allows it.

This is borrowed craft, as all good craft is: the pattern came from a proven
distro of agents, and Ymir clad it in its own names. The seeress keeps her old
work; only her garb is Norse. The plain telling of the mechanism — the tiers, the
stages, the means of proof — lives in [`docs/session-start.md`](session-start.md).

*The seeress speaks before the smith lifts the hammer; the wise seat is taken
before the first blow.*

## XIV. The Open Forge (external contribution)

Ymir is not a closed hall. Anyone may fork the repo, work in their own copy, and
send a pull request back to the main tree. The gate is open — the law is simple.

### The Fork Law

1. **Fork** the repo on GitHub.
2. **Clone** your fork, make changes on a feature branch.
3. **Open a PR** against `zerwiz/ymir:main` (or `zerwiz/ymir:main` if you
   cloned from the personal fork).
4. **One thing per PR.** A PR does one focused thing — a fix, a feature, a
   refactor.
5. **No secrets.** Never commit `.env.local`, `.env.realm`, API keys, tokens.
6. **Norse naming.** Name subsystems for the figure whose role matches its work.
7. **Human approval.** All PRs require explicit approval from the Allfather.

### The Agent's Path (Eindri)

Every agent in the Ymir tree carries the **pr-ops** skill — the pull request
lifecycle. It pairs with **git-ops** (branch creation, commits, sync) so the
full workflow is scripted:

```
1. git-ops create_branch → feat/my-change
2. Make changes, commit (git-ops safe_commit)
3. git-ops sync_upstream → push + rebase
4. pr-ops pr-create feat/my-change → opens PR
5. pr-ops pr-status → check CI
6. pr-ops pr-merge → request human approval
```

The skill is at `.agents/skills/pr-ops/SKILL.md`. It is the standard path for
any agent that needs to send work back to the main tree.

### The Repository Today

The repo is the body — one tree, one machine, all realms carved from it.
It carries:

- **The platform** — Hlidskjalf (portal), Brokk (agent runtime), Ratatoskr (A2A)
- **The smithy** — Smíðja (agent factory, Völundr orchestrator)
- **The realms** — Svartalfaheim (tenant workspaces), Midgard (shared assets)
- **The gates** — Bifrost, Heimdall, Gjallarhorn, Utgard, Yggdrasil
- **The skills** — 21+ Norse-named capabilities in `.agents/skills/`
- **The plans** — 20+ architectural plans in the plan ledger in the vault (`$YMIR_HOME/svartalfaheim/<realm>/projects/<project>/plans/`)
- **The lore** — this file, the load-bearing allegory

*The forge is open. The hammer falls for anyone who brings good metal.*

## XV. The Allfather's Seat (and the cloth of the halls)

There is one operator, and it is the **Allfather**. The smithy was borrowed from
an older shop and still calls the caller *engineer* in its ledgers — that is the
borrowed word and it stays in the books, but in the halls of Hlidskjalf the seat
is named true. When the ledger of runs is read, the column is **Allfather**.
When a phase is traced, the one who called it is the Allfather. No borrowed
title is worn on the wall.

### The cloth of the halls

Every hall wears the same cloth. A picker, a list, a form — none of them hangs
raw. A list that spills past the frame, or a control that ignores the realm's
tint and steel, is a hall that was left unroofed. Three rules hold:

1. **The realm's cloth.** Colours, radius, and type come from the theme tokens —
   never a stock browser control dropped in bare.
2. **The frame holds.** Long catalogs are held in a scroll of the hall's making,
   searched and thinned, so the wall never stretches to the floor.
3. **The hand reaches.** Anything the eye sees, the hand can touch: the prompts
   of an agent are opened from that agent, not hunted in a separate room.

### The three new seats

- The **Ledger of Runs** — the smithy's whole account rendered true: runs,
  tokens, cache and cost, the local and the cloud split, and what the work
  would have cost on the great vendors. Every figure is counted, none guessed.
- **Völundr's Long Table** — the oracle's chat: he keeps the last **forty**
  exchanges in view, and he **drinks from the well before every dispatch**, so
  no answer is spoken dry. The thread is his to keep, split, and clear.
- The **Prompt Anvil** — in the Forge, the words that command each agent are
  laid open and may be struck and re-set by the Allfather's own hand.

*One seat, one cloth, one open anvil: the hall is built for the hand that
calls.*

## XVI. The Binding and the Watch (Gleipnir, Skuld, Valknut)

Three mechanisms hold the fleet together — a lock, a ledger of futures, and a
knot that binds the load.

### Gleipnir — the binding lock

**Gleipnir** was the ribbon that bound the great wolf Fenrir — thin, unbreakable,
forged from six things: the sound of a cat's footfall, the beard of a woman,
the roots of a mountain, the sinews of a bear, the breath of a fish, and the
spit of a bird. In Ymir, Gleipnir is the **session lock** — one session, one
reins. When Sága speaks at session open, she binds Gleipnir so no other harness
may hold the seat. The lock is a file (`.lock`) that holds the live PID of the
harness process; when the process dies, the lock breaks.

- `bin/vault/gleipnir-lock-lib.sh` — lock/unlock primitives
- `bin/agents/brokk-lease.sh` — acquire/release a lease (Gleipnir's grip)
- `bin/agents/brokk-lease-lib.sh` — lease helpers

**Rule:** a broken lock means the seat is free; a held lock means the seat is
occupied. No two sessions may hold the same seat.

### Skuld — the branch outcome

**Skuld** is the youngest Norn — she who *shall be*. She sees the future of every
branch, the outcome of every merge, the shape of what will be. In Ymir, Skuld
is the **branch outcome tracker** — every branch that enters the tree is given
a prompt, a review, and an outcome. The outcomes are durable; they survive
reboots, resets, and context compaction.

- `bin/skuld/skuld-branch-prompt.sh` — generate the review prompt for a branch
- `bin/skuld/skuld-branch-outcome.sh` — record the outcome (approved, rejected,
  merged, abandoned)

**Rule:** no branch merges without Skuld's verdict. The outcome is carved into
the branch's durable store and observed into Mimirsbrunn.

### Valknut — the load mechanism

**Valknut** is the knot of the slain — three interlocking triangles, the mark
of the Allfather's choice. In Ymir, Valknut is the **load mechanism** — it assembles
the agent config, the Eindri dispatch, the harness settings, and the startup
memory budget into a single coherent payload before the first turn.

- `bin/seat/valknut-load.sh` — load the full agent configuration
- upstream `crew-dispatch.json` dispatch schema (provenance; Ymir ships `eindri-dispatch.json`)
- `.agents/config/eindri-dispatch.json` — Eindri dispatch schema
- `config/cron.yaml.example` in the tree, and the live `cron.yaml` in the hoard — Nornir schedule
- `.agents/config/startup-memory-budget` — memory limits at boot
- `config/agents.yaml` in the hoard (the roster) and `.agents/agents/` in the tree — harness profiles for Eindri workers

**Rule:** Valknut loads once at session start. What it loads is the shape of
the fleet for this session — agents, models, memory budget, cron schedule.

---

## XVII. The Diagnostics and the Brief (Vor, Erindi)

Two mechanisms govern how work enters the forge and how the fleet's health is
monitored.

### Vor — the vigilant one

**Vör** is the goddess who sees everything — she has a memory so sharp that
nothing escapes her. In Ymir, Vor is the **diagnostics and Eindri state** engine.
She bootstraps the fleet, checks Eindri state, and reports health.

- `bin/records/vor-crew-state.sh` — check the state of all Eindri workers
- `vor-diagnostics` skill — bootstrap + diagnostic reasoning

**Rule:** Vor runs before every dispatch. If the Eindri are unhealthy, the dispatch
is delayed or rerouted.

### Erindi — the errand

**Erindi** is the Norse word for *errand* or *brief*. In Ymir, the erindi is
the **task brief** — the structured format that carries a task from the Allfather
through Völundr to an Eindri worker. It defines the scope, the acceptance criteria,
the constraints, and the expected output.

- `bin/agents/erindi-brief.sh` — generate and validate an erindi brief

**Rule:** every task enters as an erindi. No task is dispatched without a brief.

---

## XVIII. The Shape-Changer and the Consent Gate (Hamr, Frigg)

Two mechanisms govern how the fleet adapts and how consent is obtained.

### Hamr — the shape-changer

**Hamr** means *shape* or *form*. In the myths, shape-changers take different
forms to accomplish different tasks. In Ymir, Hamr is the **harness adapter** —
it translates between different agent harnesses (Pi, OpenCode, Claude Code,
Cursor) and presents a unified interface.

- `bin/fleet/hamr-harness.sh` — harness adapter script
- `hamr` skill — per-harness adapter reference

**Rule:** Hamr adapts; it does not decide. The harness shape changes; the
fleet's job does not.

### Frigg — the consent gate

**Frigg** is the queen, the Allfather's wife, who knows the fate of all but cannot
reveal it until it comes to pass. In Ymir, Frigg is the **consent gate** —
the authority that asks the user before any action that cannot be undone.

- `frigg-consent` skill — consent / ask-user authority gate

**Rule:** Frigg speaks before the hammer falls. No irreversible action proceeds
without her consent.

---

## XIX. The Earth and the Decision-Hold (Jörð, Urðr)

Two mechanisms govern project tracking and decision lifecycle.

### Jörð — the earth goddess

**Jörð** is the earth herself, mother of Thor. In Ymir, Jörð is the **project
registry** — the living record of every project, its posture, its delivery
state, its dependencies.

- `jord-projects` skill — project registry + delivery posture

**Rule:** Jörð remembers what exists. Before any new project is forged, Jörð
is consulted.

### Urðr — the decision-hold

**Urðr** is the eldest Norn — she who *was*. She measures the past, holds
decisions, and reconciles the Allfather's hold.


**Rule:** Urðr holds what has been decided. A decision held by Urðr cannot
be silently overwritten; it must be explicitly closed or updated.

---

## XX. The Recovery and the Away Mode (Sýn, Hvíld)

Two mechanisms govern worker health and idle supervision.

### Sýn — the seer

**Sýn** is one of the goddesses who visits every nine nights to watch over
the worlds. In Ymir, Sýn is the **stuck-worker recovery** playbook — when an
Eindri worker is stuck, failing, or unresponsive, Sýn intervenes.

- `syn-recovery` skill — stuck-worker recovery playbook
- `syn-arm-pretool-check.sh` — pre-tool check for arm
- `syn-cd-pretool-check.sh` — pre-tool check for CI/CD
- `syn-turnend-guard.sh` — turn-end guard
- `syn-watch-arm.sh` — watch arm

**Rule:** Sýn never lets a worker die in silence. A stuck worker is recovered
or replaced.

### Hvíld — the rest

**Hvíld** means *rest* or *idle*. In Ymir, Hvíld is the **away-mode
supervision** — when the Allfather is away, Hvíld keeps watch, handles
routine wakes, and batches escalations.

- `hvild-afk` skill — away-mode supervision
- `bin/time/saga-wake-drain.sh` — wake drain for Hvíld

**Rule:** Hvíld watches while the Allfather rests. It does not act; it
escalates.

---

## XXI. The Update and the Relay (Ymir-update, Gjallarhorn-relay)

Two mechanisms govern self-maintenance and external communication.

### Ymir-update — the self-update

**Ymir-update** is the **self-update mechanism** — it updates the running
system and its workers without human intervention, within bounds.

- `ymir` skill (update asset) — self-update the running system + workers

**Rule:** Ymir-update is safe. It never breaks the forge; it only sharpens
the tools.

### Gjallarhorn-relay — the public relay

**Gjallarhorn-relay** is the **public relay** — it posts replies to external
channels (X/Twitter, Discord) from inside the fleet.

- `gjallarhorn-relay` skill — public relay replies (X/Discord)
- `bin/forge/gjallarhorn-notify.sh` — notify script
- `bin/desktop/telegram-bot.sh` — Telegram bot integration

**Rule:** Gjallarhorn-relay speaks only what the fleet has decided. It does
not originate; it broadcasts.

---

## XXII. The Nornir's Array (Nornir-events, Nornir-quota)

The Nornir do not just schedule — they select and source.

- **Nornir-events** — process→event sources. Every running process is
  converted into an event that enters the fleet's event stream.
- **Nornir-quota** — quota-aware dispatch array selection. Before dispatch,
  Nornir checks quotas and selects the right array of workers.

**Rule:** The Nornir see past, present, and future. They schedule (past),
select (present), and source (future).

---

## XXIII. The Agent Fleet (the Einherjar)

The Einherjar are the gathered warriors — the agents who serve the Allfather.
Each is named for the figure whose role matches its work.

| Agent | Norse | Role | File |
|-------|-------|------|------|
| **Brokk** | Brokk | Primary agent — the bellows, the forge driver | `.agents/agents/brokk.md` |
| **Sindri** | Sindri | The smith — code synthesis, refactoring, tests | `.agents/agents/sindri-developer.md` |
| **Bragi** | Bragi | The poet — marketing, content, social | `.agents/agents/bragi-marketer.md` |
| **Huginn** | Huginn | The thought — research, web search, analysis | `.agents/agents/huginn-researcher.md` |
| **Mimir** | Mimir | The planner — memory, recall, planning | `.agents/agents/mimir-planner.md` |
| **Kvasir** | Kvasir | The wisest — scout, reconnaissance | `.agents/agents/kvasir-scout.md` |
| **Forseti** | Forseti | The reconciler — reviewer, compliance | `.agents/agents/forseti-reviewer.md` |
| **Snotra** | Snotra | The wise-woman — the meeting agent: the ear, the record, minutes, promises, the outbound gate (`systems/snotra/`) | `.agents/agents/snotra-ear.md` |
| **Galdr** | Galdr | The master builder — runtime, CLI, ergonomics | `.agents/agents/galdr.md` |
| **Rödd** | Rödd | The voice, as an app — the window, the desk shell, the pipeline | `apps/rodd`, `bin/voice/voice-door.sh` |
| **Nanna** | Nanna | The one who answers in Rödd — the assistant, a she, and never Skírnir | `apps/rodd/patch/patch-ui.py` |

**Rule:** Every agent carries its rune of introduction (Agent Card). Every
agent reports to Brokk. Brokk reports to the Allfather.

---

## XXIV. The Midgard Commons

**Midgard** is the world of humans — the shared space between realms. It holds
what belongs to all houses, nothing to one.

| Path | What it holds |
|------|---------------|
| `midgard/design-system/` | Theme tokens, icons, rune glyphs, component rules |
| `midgard/github_org_repos/` | GitHub organization repo inventory |
| `midgard/shared-packages/` | Shared npm/Python packages |

Midgard holds **public-by-design** cross-tenant assets only. Company knowledge —
policies, vision, specs, client names — is **tenant data** and lives at
`$YMIR_HOME/hodd/identity/companies/`. A company wiki here would publish that
company's internals in a public repo.
| `midgard/infrastructure/` | DB schemas, Caddyfile, cloudflared, oauth2-proxy |

**Rule:** Midgard is shared. No realm may mutate another realm's Midgard assets.

---

## XXV. The Wyrd Database

**Wyrd** is fate — the inescapable shape of what will be. In Ymir, Wyrd is the
**workspace RAG database** — it indexes every file, every commit, every change,
so that recall is fast and accurate.

- `bin/records/wyrd-db.sh` — Wyrd database operations
- `bin/records/workspace-rag.sh` — workspace RAG indexing

**Rule:** Wyrd remembers everything. It does not judge; it retrieves.

---

## XXVI. The Toolchain and the Justfile

**The toolchain** is the unified entry point for all Ymir operations. It wraps
individual scripts, validates arguments, and routes to the right tool.

- `bin/gates/toolchain.sh` — unified toolchain entry point
- `justfile` — task runner (replaces Makefile)

**Rule:** The toolchain is the door. Everything enters through it.

---

## XXVII. The Entity Graph

**The entity graph** is the knowledge graph of every company, project, and
relationship in Svartalfaheim. It maps ownership, dependencies, and delivery
posture.

- `svartalfaheim/way-of/workspace/memory/entity_graph/` — entity graph data

**Rule:** The entity graph is append-only. Changes are new entries, not edits.

---

## XXVIII. The Veil and the Glitnir Gate

Two gates govern what passes and what is reviewed.

### The Veil — the anti-hallucination gate

**The Veil** is the filter between what the well remembers and what is spoken.
Before Völundr dispatches a single smith, he passes every plan through the Veil,
asking: *is this grounded in what the well holds, or is it spun from air?*

**Rule:** Nothing passes the Veil without evidence from Mimirsbrunn.

### Glitnir — the review gate

**Glitnir** is the shining hall where the gods hold their judgments. In Ymir,
Glitnir is the **human review gate** — every PR, every merge, every production
deploy must pass through Glitnir. The Allfather is the judge.

**Rule:** Glitnir never auto-approves. Human approval is always required.

---

## XXIX. The Full Skill Index

The complete index of all Norse-named skills in Ymir:

| Skill | Norse | Purpose |
|-------|-------|---------|
| `galdr` | Galdr | Agent-CLI ergonomics + master builder of the runtime |
| `tyr-check` | Tyr | The judge — 10 Galdr principles + runtime gates |
| `smidja` | Smiðja | The smithy — roster, phases, envelopes, factory |
| `hvild-afk` | Hvíld | Away-mode supervision — routine wakes, batched escalations |
| `saga` | Sága | session bearings: fleet digest (/bearings) + recap (/ahoy) |
| `muninn-stow` | Muninn | Session-knowledge curation, routing, persistence |
| `jord-projects` | Jörð | Project registry + delivery posture |
| `urdh` | Urðr | Allfather-hold lifecycle |
| `frigg-consent` | Frigg | Consent / ask-user authority gate |
| `vor-diagnostics` | Vör | Bootstrap + diagnostic reasoning |
| `nornir` | Nornir | fate & schedule: events + quota |
| `gjallarhorn-relay` | Gjallarhorn | Public relay replies (X/Discord) |
| `eindri-homes` | Eindri | Isolated worker homes (provisioning) |
| `syn-recovery` | Sýn | Stuck-worker recovery playbook |
| `ymir` (update) | Ymir | Self-update the running system + workers |
| `hamr` | Hamr | Per-harness adapter reference |
| `pr-ops` | — | PR lifecycle — create, update, check status, request merge |

**Total: 21 skills.** All Norse-named except where the name was already taken
by a borrowed anvil (pr-ops). Local-model operation is a galdr asset, not a skill:
`assets/local-models.md`.

---

## XXX. The Complete Frame

How to read the full Ymir tree:

1. **Ymir** is the body — one repo, one machine, all realms carved from it.
2. **Yggdrasil** is the tree — worktrees and branches keep parallel work alive
   without collision.
3. **Svartalfaheim** holds the shop floors — never work outside your realm.
4. **Midgard** is the commons — shared assets, nothing to one realm.
5. **Mimirsbrunn** is the well — drink before you act, water it afterwards.
6. **Runes** are the ledger — a rune carved stays carved.
7. **Ratatoskr** is the messenger — every agent carries its rune of introduction.
8. **Völundr** is the eye — he drinks from the well before every dispatch.
9. **Völundr** is the smithy master — he leads Smíðja and dispatches its smiths.
10. **Gleipnir** is the lock — one session, one reins.
11. **Skuld** is the outcome — every branch has a verdict.
12. **Valknut** is the load — config assembled once at boot.
13. **Vor** is the watch — Eindri state checked before dispatch.
14. **Erindi** is the brief — every task enters structured.
15. **Hamr** is the shape — harness adapter, unified interface.
16. **Frigg** is the consent — no irreversible action without her word.
17. **Jörð** is the earth — project registry, living record.
18. **Urðr** is the past — decision-hold, reconciliation.
19. **Sýn** is the seer — stuck-worker recovery.
20. **Hvíld** is the rest — away-mode supervision.
21. **Wyrd** is the fate — workspace RAG database.
22. **The Veil** is the filter — nothing passes without well evidence.
23. **Glitnir** is the gate — human review, always required.
24. **Houses** are the ventures — the fleet forges for them.
25. **The Einherjar** are the agents — eight specialists, one primary.
26. **The toolchain** is the door — everything enters through it.
27. **The entity graph** is the map — ownership, dependencies, posture.
28. **The cloth of the halls** — realm colors, frame holds, hand reaches.
29. **The three seats** — Ledger of Runs, Völundr's Long Table, Prompt Anvil.

*The giant stands, and from it the worlds are carved — light metal first,
Rut steel after. The lock is bound, the bridge is up, the Nornir are at their
loom. The seat is taken. The forge is lit.*

Smíðja's work is only as trustworthy as the sight of it. The observer (**Huginn**)
keeps the ledger; **Smíðja's eye** is the live trace UI — a Vue + Bun app that
polls the smithy's own SQLite trace and draws the run: sessions, phase lanes,
envelopes, gates and their evidence, decisions, stats, and Völundr's memory.

One trace, one face — plus an optional dev face:

| Face | Port | What it is |
|---|---|---|
| API + built UI | `127.0.0.1:8437` | Bun server, read-only over `smidja/smidja_data/smidja.db` (`bun:sqlite`); serves the built Vue `dist/` on the same port |
| Dev UI (optional) | `127.0.0.1:8438` | Vite dev server, only with `SMIDJA_VIZ_DEV=1`; proxies `/api` → `:8437` |

Open the visualizer at **`http://127.0.0.1:8437/`**.

- The trace DB is **repo-local**: `$YMIR_ROOT/smidja/smidja_data/smidja.db`.
  Any Smíðja run writes it; the Hlidskjalf gates (Sessions / Trace / Decisions /
  Stats) and this visualizer both read it.
- Ports are overridable: `SMIDJA_VIZ_API_PORT`, `SMIDJA_VIZ_UI_PORT`. The SPA's
  link uses `VITE_VISUALIZER_URL` (default `http://127.0.0.1:8437`).

### How it is raised

`scripts/start.sh` raises the whole seat in one command, and `scripts/stop.sh`
lowers it:

1. Hlidskjalf SPA — `:3888`
2. Hlidskjalf gate API — `:3889` (`apps/hlidskjalf/server`, reads the runtime)
3. Smíðja visualizer — `:8437` (`CMD_DB=<repo>/smidja/smidja_data/smidja.db`; API + built UI)
4. Nornir cron + Bifrost bridge

```bash
scripts/start.sh      # raise: SPA :3888 · gate API :3889 · visualizer :8437
scripts/stop.sh       # lower them all
```

The **Sessions** gate (Hlidskjalf) carries **Open visualizer**, which opens
`http://127.0.0.1:8437` in a new tab; it also has **Refresh**, and the app polls
`smidja.db` every five seconds so a newly-finished run appears on its own.
Hlidskjalf and the visualizer are two windows on the same smithy: the seat that
sees all of Ymir, and the eye on the work in the fire. Open them side by side.

*The seeress keeps the ledger; the eye keeps the fire in view.*

---

## XVII. The Renewal and the Healing (Gróa, Eir)

The tree does not stay young on its own. Two figures tend it when the work is
not going forward but must still be made right: one who **renews**, and one who
**heals**.

**Gróa** is the *völva* — the shamaness whose name means *to grow*. In the old
tales she comes to mend what battle has left broken. In Ymir she is the
**updater shaman**: she fast-forwards Brokk and every registered Eindri-home to
the latest from origin — never forcing, never stashing, advancing only a clean
fast-forward, and skipping anything dirty, diverged, or offline — then mends the
tree forward through its migrations and fleet preferences. **Brokk** runs her;
**Galdr** owns the assets she must be reflected in the moment the instruction
surface moves (`galdr-reread`); the `groa-update` skill (`/updateymir`) is her
door. She lives in `bin/agents/groa-update.sh`; `bin/agents/brokk-update.sh` is her old name,
kept as an alias.

**Eir** is the goddess of healing, counted the best of physicians — she who
mends and spares. In Ymir she is the **doctor**: she composes every surface that
owns its own health (the `*-ensure.sh` tools, the memory well, the MCP wiring,
the session lock, the migrations), tells the Allfather plainly which are whole
and which are broken, and — on `fix` — mends what can be mended safely. Gróa
keeps the tree *current*; Eir makes it *work*. She lives in `bin/agents/eir-doctor.sh`.

Where **Gleipnir** binds one session to the reins and **Sýn** keeps the watch,
Gróa and Eir keep the machine itself alive between those sessions: the one
renewing, the other healing.

*The völva renews the tree; the healer mends what breaks under it.*

## XXXI. The Weaving of the Halls

Three halls stood apart — the high seat, the smithy, the seat by the fire —
each wearing its own cloth, none sharing the stone and the bronze. Then the
weave was thrown across them at once, and the halls became one look: the
panels of the seat, the tokens of the smithy, the cuts of the high seat all
read the same tokens, and the blue that had marked foreign text was struck
from them. The default of the smithy was named **Fensalir**, the weaving
halls themselves, and the old overrides still won when a user willed them.

And because the saga must be seen, not only read, the **Óðrerir** was raised
on the landing — the cauldron of the mead of poetry, poured live: a deck
of dealt slate, a carved ledger of what is underway and what has landed and
what is charted, fed by real state from the machine. Every door in every
hall gained the rune ᛟ, To the Hall, and the landing gained its own.

The smiths themselves became a woven thing: each finished work files its
saga, the bridge wakes the forge-master, and the wake that would echo is
guarded — once drained, it is not re-told. The realm took its name, the
hoard was mapped, and the day's whole weave was folded into main and pushed
to the world's door.

*The halls share one cloth; the mead pours; the rune points home; the saga
files itself.*

---

## XXXII. The Reforged Watch, the Judge, and the Roads That Cannot Die (2026-09-27)

> A new chapter, appended whole. The halls grew by a dozen names this day; the
> chronicle must not lie about what stands. Nothing above is rewritten — the old
> stanzas hold their truths; these are the truths that came after.

### Sýn, the Standing Watch

The old watch died with the session that kindled it — and when the session went,
the hall went blind, turn after turn: *"supervision is off."* The reforging is
done. **Sýn** — the watch — is now a **service**: one standing watcher per hall,
a child of *systemd* itself, so no session's death can take it. It is **idle-not-
dead** — it watches even when the hall is empty — and it wears a lease, so a
heartbeat is always knowable. It cannot fall with the session; it was never the
session's.

### Forseti, the Judge

Every harvest used to come to the Allfather's hammer on the forgemaster's word
alone. Now a **judge** stands at the gate: **Forseti** — the one who genuinely
settles disputes — a dedicated reviewer, fierce in auditing. He is read-only by
law: he never touches the branch; he *verifies*. The worker's report is to him a
hypothesis; the command's output is the evidence; anything he cannot re-prove is
a rework item, and a silent pass is a failure of the judge. His verdict —
`APPROVE` with *seal-ready*, or `NEEDS-REWORK` with a line-numbered list — holds
the Allfather's hammer until it is earned. And the spine is forged so that **every
`done` sends the judge out on its own**: no errand may claim completion and hide
from his bench.

### Gná, the Messenger (the wake road)

The old road woke the hall by a single thread that any pause could fray. The
reforged road is a **durable queue**: a worker's terminal act — one command —
writes three marks (the status line, the report on the shelf, and the wake itself)
so that even with no watch and no sweep, the news waits on disk. **Gná** is the
name of the carrying: the failsafe sweep that gathers undelivered reports and
questions, the catch-up that runs the moment a watch re-arms, and the ack that
eats only what it saw — never a newer wake. A finished worker can be *quiet*, but
it cannot be *hidden*; and the workers may always call the hall directly — a
`needs-decision` or a question rides the same road home.

### Vörðr, the Wardens

The gates of the hall are now wards, and the wards are named **Vörðr**. They are
not decorations: a push without its fix-note is refused; a broken service format
is a loud finding; a body that would write the canonical chain is stood down —
the heart is the *only* writer of the record (Law 7), and the ward remembers the
one day the chain forked. Wards judge, they do not watch from the wall.

### The Engine (the deep forge)

The flat script-hoard is being deepened, not torn down. **The Engine** —
`src/ymir_runtime/` — is one module with four verbs (*seat · status · send ·
stop*), forged behind the old doors so every door stays a door. The serpent eats
its own tail: strangler-style, the gods of old (`fm-spawn`, `fm-teardown`, the
watch itself) give their seams to the engine one at a time, each with a parity
proof — the old door and the new module must answer the same. What was tested only
end to end is now testable beside the module: a real errand seated, watched,
reaped, all through the engine.

### The Gateway (the one door)

Each body fronts the record — the well, the ticket-hall, the skills — through
**one local door**: the gateway. Attached, it proxies the resolved heart (tailnet
first, LAN fallback, loopback on the heart itself). Heart dark or no network at
all, it serves from its cached catalog, queues writes into the body's own
journal, and never hangs a harness. The well is special: engram is local-first on
every seat, so the well is served from the local store **always**. A body's
config never changes when the heart's address does — it points at its own door,
which remembers how to degrade.

### The Heart on the Always-On Box

The map was redrawn by the Allfather's word: the **heart** is the machine that is
*always on* — for the record's first duty is always-on, not compute. The memory
(home, engram, ledger, plans) lives there; the fold runs there; the headless
heart's schedule persists (`BROKK_NORNIR_PERSIST=1`) even with no seat. The
**forge** is the machine with the compute — models, bench, heavy smiths — and
though it sleeps sometimes, that is lawful, for it never held the record. The dev
bodies are full halls from their own faces, offline first-class: a body works
when the heart is dark and reconciles when it returns, journaled and idempotent.
The warm replica reads and takes intake — never a second live writer.

### The Federation (several Ymirs, one company)

Beyond one mind with many bodies lies **several minds with one company**:
operator Ymirs, each fully private, joined by **explicit grants** — signed by
each Heimdall — over a shared namespace: tickets, plans, and the project's memory
on one company heart; each Ymir working fully offline from its cache and journal,
catching up on reconnect. The grants law is a ward: a grant that crosses the
realm law without the signatures is refused at load. The Óðrerir company view —
the mead hall where the shared company's work is seen — is the next carving.

### The Roads That Cannot Die

Whatever else the future cuts from Ymir, these roads are law now: the **watch**
does not fall with a session; the **wake** cannot be eaten by an ack; the
**judge** meets every harvest before the hammer; the **ward** refuses the
silent lie. The chronicle is appended, not rewritten — because a rune that is
carved cannot be un-carved.

---

## XXXIII. The Seat, the Process, and the Helm (2026-09-28)

> A new chapter, appended whole. The halls run on THREE different kinds of
> being, and the confusions between them cost a day's churn. The chronicle now
> names them once, so the machine never re-teaches what this day paid for.

**The session is a rune-scroll, not a body.** Every seat's session is a file —
a `*.jsonl` saga of its own turns — that is durable and resumable. A session may
be carried by many bodies (processes) across its life: a restart is a NEW body
wearing the same scroll. One scroll, many bodies over time; one body, one scroll
at an instant. **PID and session are never the same thing;** pid is a moment,
session is a life.

**The helm is a process claim, not a session right.** The machine lock holds ONE
pid at a time — the seated primary. When a session restarts it gains a new pid
and must **re-seat** to regain the helm; a stale seated-marker (a dead pid) is a
lie the ward must catch. The Phase-0c law stands: no process may take the helm
from a living owner.

**An errand weaves all three.** A task-id ↔ a pane ↔ one live pid while seated —
and always a DURABLE record (status · inbox · report) that outlives the pid,
which is why the inbox road answers an errand whose body has already ended.

**The Watch answers to neither.** The standing arm is a systemd body with a
lease — deliberately session-independent. It cannot lose the helm because it
never held one. The three beings of the hall: the scroll (session), the body
(pid), the seat (helm) — and beyond all three, the watch.
## XXXIV. The Carving in Motion — the film series (2026-09-29)

The thirteen rune chapters of the halls are a ready-made season, in saga
order, and each is a myth whose mechanism is already a subsystem. They are now
planned for film. The plan lives in the operator's vault at
`~/Documents/ymirhome/hodd/plans/video/` — two documents, both dated:
`ymir-cinematic-series.md` (the full build, with machine detail) and
`film-series.md` (the ymir-facing cut — the series, the beat sheet, the cast,
the pipeline, the social rules).

Two things are settled here because the film depends on them, and both were
open questions in the pack:

- **The watch and the judge are named.** The film pack left the watcher eye
  and the figure with the scales anonymous; the frame has always called them
  **Sýn** (§XX, §XXXII) and **Forseti** (§XXXII). The films use the names. An
  allegory with unnamed figures is decoration.
- **The shield-wall is canon.** "It's not the individual strength of the axe.
  It's the weight when ten men press together" — the best line the mythology
  has, and until now it existed only in a cancelled render on one machine. It
  is the pilot film. Ten men press together; that is the whole argument for
  orchestration, and it is Ymir's argument made in the register Ymir speaks.

The films obey the same law as the halls: append-only, no readable text in the
picture, the palette never mixed, and the **turn** in every episode — the
moment the myth and the machine diverge, which is the only reason to film a
myth at all.

---

## XXXV. The Forgotten Names — the clock, the calendar, and what landed without its entry (2026-10-18)

The Allfather said it plainly: *"we are missing a lot in lore.md."* He is right, and the cause
is worth writing down with the repair. **The naming law is not a ceremony — it is how the house
remembers what a thing IS.** A capability that lands without its figure is a capability nobody
can speak about: it gets called by a filename, and the filename then drifts (which is exactly how
a display tool came to live inside an application's folder, Rule 23).

This section is the repair, appended (Rule 06) — one entry per figure that was absent, with what
it is, why the name fits, and whether it is **built** or **planned**.

### Sól — the clock (built 2026-10-18)

**Sól** is the sun, and she does not decide anything: she *marks the time*. She rides ahead of
the wolf and never turns back — which is what a timestamp is. `bin/time/sol.sh` is her door:
`now` (local, UTC, epoch, the zone and where it came from), `iso`, `utc`, `epoch`, `stamp`, `tz`,
`add`, `diff`, `context`, `check`.

Her law, learned on the day she was forged: **time is measured on instants, never on the wall
clock.** Subtracting two zone-aware datetimes in Python is *wall-clock* arithmetic, and the
skipped hour of a daylight-saving change vanishes in silence — measured: 2026-03-29
`01:00 → 04:00` in Europe/Helsinki is **two hours elapsed and three on the calendar**. Sól
answers both and never confuses them; a wall time that never existed is normalised to the real
reading. Her `check` refuses to call an unsynchronised clock sane, because Runes, the log and
every scheduler read her. Companion: **Mánagandr**, below, counts the months.

### Mánagandr — the calendar

**Mánagandr** ("the moon's pursuer", the wolf that runs after Máni) is why time *passes*: the
month-devourer. He is the Allfather's calendar — meetings, free windows, and what is coming —
read through Snotra's ear. Where Sól says *what time it is*, Mánagandr says *what is on the day
and when a meeting fits*. Rule: the calendar never speaks for the clock, and the clock never
guesses the calendar.

### Himinbjörg — the watchtower (built 2026-10-21)

**Himinbjörg** is Heimdall's hall at the edge of heaven, from which he sees every road. It is the
place the *warden's eyes* live: what is listening on this machine, what changed, what tried to
come in, what is unpatched. **Vörðr** (below) is the warden who walks; Himinbjörg is where he
looks from. Planned, not built: plan 81, phases S0–S8 — and the door that made it urgent was
`random.zerwiz.org`, a public tunnel answering **200 with no login** until it was taken down on
2026-10-18.

### Vörðr — the warden (built 2026-10-18; scheduled 2026-10-21)

**Vörðr** is the warden: not a gate (that is Heimdall's) and not a judge (that is Forseti's), but
the one who **composes the wards and watches the house** — the 16 gate guards, the vault, the
ssh keys, the ports. He does not replace a guard; he keeps them, counts them, and reports what he
sees from Himinbjörg. Planned: plan 81.

### Hnitbjörg — the vault (built)

**Hnitbjörg** is the mountain stronghold where Suttungr hid the mead of poetry; Gunnlöð kept it.
It is Ymir's **encrypted document vault** (`bin/vault/hnitbjorg.sh`): a LUKS2 container, sealed by
default, opened only by the operator — and the unlock key may live *on the operator's phone*
(`bin/vault/phone-lib.sh`), so the phone's own biometric lock is the second factor. The lore had
the *idea* of a vault; it never had the name. Now it does.

### Gunnlöð — the keeper of the mead (built)

**Gunnlöð** guarded the mead that made whoever drank it a poet; the Allfather won three sips of it. Ymir's
Gunnlöð is the **skill refiner**: she distils what a run actually did — the trajectories, the
mistakes, the working recipe — into sharpened skill artefacts. Where Gungnir *forges* a skill,
Gunnlöð *keeps and improves* the ones we have.

### Níðhöggr — the serpent at the root (built)

**Níðhöggr** gnaws the root of Yggdrasil forever, and will not stop. The name goes to the thing
that **breaks an endless loop**: the hallucination loop-breaker that recognises an agent turning
on the same spot and stops it, naming what it is doing. A loop is not patience; it is the serpent.

### Vingólf — the assembly hall (built)

**Vingólf** is the hall of the gods *before* they go to war — the place of assembly, not of arms.
Ymir's Vingólf is the **control-plane hub**: coordination, identity and sync across substrates.
Its law is in its name: **it never executes code.** A hall assembles; it does not fight.

### Reginn — the keeper who remembers (built)

**Reginn** was the smith who raised Sigurd — patient, exact, and the one who remembered the
history of the hoard. Ymir's **Reginn the Elder** is the **records keeper**: the plan ledger, the
documentation shelves, and the well. He **reads the elders before writing** and reconciles; he
never contradicts the record. He is the reason this very section could be written at all.

### Herdr — the seat backend (built)

**Herdr** is Ymir's terminal-backend: the panes a sub-agent is seated in, the tab a worker owns,
the session a shell survives in (`bin/seat/herdr-*`, protocol 14+). He is the *bench* rather than
a god — the lore's own register for a tool that holds others steady. **Þjazi** is the
presentation layer above him; Herdr is where the work actually sits.

### Sessrúmnir — the seat of many (built)

**Sessrúmnir** is Freyja's hall — "seat-room", the hall that seats many at once. It names the
**desktop seat**: the GUI window over the Pi and OMP coding agents (`apps/sessrumnir`). The lore
listed the *seats* as a concept and never named the hall — which is how the display tool came to
be filed inside it (Rule 23). A hall is where the seats are; it is not a toolbox.

### Brimir — the hall of Allfathers (planned)

**Brimir** is the hall of the *good* — the place where the righteous gather after Ragnarök. Ymir's
Brimir is the **federated room across operators**: their Ymirs joining by A2A, each keeping its
own record. Planned: plan 74.

### Gladsheim — the fleet room (planned)

**Gladsheim** is the gods' own hall — the great one, where they sit in council. Ymir's Gladsheim
is the **fleet room**: one durable room where the whole fleet talks and the operator answers
back. Distinct from Brimir by *who* is in it: Gladsheim is our fleet; Brimir is many operators.
Planned: plan 73.

### Gimlé — a product, and the lesson of Rule 21

**Gimlé** is the hall that survives — "the place of flame", the hall brighter than the sun, where
the good live after the world ends. It is **a product of Whynot Productions, not a company** —
and the reason Rule 21 says a realm and a shelf may not share a name (the `life/work` collision
recorded there). The lore did not know this name; the rule file did.

### Kádlín — the broad slice (built)

**Kádlín** is the figure of the *broad* task: the one who takes a large slice at once, many files
in one pass, when the work is wide rather than deep. She rounds out the Eindri specialists beside
**Kvasir** (recon), **Sindri** (the code smith), **Bragi** (the voice) and **Huginn** (the raven
that reads).

### Jev — the decision layer, and the naming question left open

**Jev** (TypeSafe AI) is not a Norse figure, and the law is clear: **an adopted engine keeps its
own name** — as `llama.cpp` does. What needs a name is the *capability*: Ymir asking a question
and getting a **choice with a confidence** in milliseconds instead of a paragraph. Built
2026-10-18: `/v1/systemone` served locally on `:8090` — `Julia-1`, `Kev-4B`, `Clef` and OpenJev —
answering routing, yes/no and ordered-score questions. The naming is **left to the Allfather**,
with candidates in the register (Ullr, the sure aim; Víðarr, the silent one who acts at the
decisive moment) rather than chosen here.

### Why they were missing — and the law this repairs

Each of these landed as **code before lore**: a script, an app, a service. The registry
(`.agents/assets/agents/naming.md`) gained the row; this document — where a reader *learns what
the house is for* — did not. From here the order is the reverse: **a capability gets its figure
when its plan is written, not when someone notices the lore has a hole.** A name is how the house
thinks; a filename is how it forgets.

## 2026-10-21 — Garmr, the hound at the gate (appended)

**Every capability that lands needs its figure** (this section's own rule, 2026-10-18), and one
landed without it: the guardian. The hound is **Garmr** — the bound hound at the gate of Hel, whose
barking is an omen. He is *bound* because a watcher that roams is a watcher you cannot reason
about; he *barks* because that is the whole of his duty: notice, and say so.

**What is his:** the senses. What executes (with the command line redacted), who opens the meeting,
evidence and vault shelves (the path as a hash), a change to an identity file or a persistence
surface, what starts listening, what connects to a host we did not name, and which signal was sent
to which process. `bin/ward/garmr.sh` is the door; `bin/ward/garmr-smoke.sh` is his own proof.

**What is not:** judgement. **Vörðr** judges (his report composes Garmr's findings), **Runes** keeps
the record, **Gná** carries the bark to the desktop and now the pocket, and **Himinbjörg** —
built the same day — is the watchtower in the high seat: the panel that shows the heartbeat, the
counts and the newest severe finding with the rung that answered it.

**Two statuses are repaid by this section.** *Himinbjörg* was marked "planned, with the security
ward" and is now built (`/api/ward` and the **ᛉ hound** chip in Hlidskjalf). *Vörðr* was marked
"planned" and is built (`bin/ward/verdr.sh`, composed into Eir's `ward` surface); what he still
lacks is a schedule, which is named debt in plan 98, not a missing capability.

**His law, in one line:** *metadata only, and no model in the alert path.* A guardian that logs
content is a leak with a badge; a guardian that asks a model what severity a fact is has handed the
most expensive judgement to the least accountable thing in the house.
\n

## Rödd and Nanna — the app and the voice inside it (2026-11-11)

His correction, and the law it makes: *"the apps are named rödd. not the assistant in the app. the female."*

**Rödd is the app.** She is named for the noun: Old Norse *rödd*, a voice, an utterance — a feminine word.
Rödd is the window, the desk shell, the pipeline and its door (`apps/rodd`, `bin/voice/voice-door.sh`), and
when a machine says "Rödd is down" it means the app, not a person.

**Nanna is the voice inside her.** Baldr's wife, the kindest in Asgard — a companion who answers and
remembers, never a servant. She is a **she** in every line the house writes about her, she introduces herself
as Nanna, and she is addressed as Nanna. Chosen at his word from four figures (Nanna · Iðunn · Hlín · Sjöfn)
because the alternative was a servant, and this house had already tried a servant.

**Skírnir is neither.** He is the messenger the house later pared down to a fixed set of doors
(`systems/skirnir/`) — the assistant the Allfather calls *"the nerfed assistant"*. He keeps his own name, his
own work and his own shelf, and he never answers in Nanna's window. A window that says *"You are Skírnir"* is
mislabelled software, not a character choice.

The sentence to hold: **Rödd is the hall speaking; Nanna is the one who answers in it.**

## Bilskirnir, Fulla and Sökkvabekkr — the business hall and the deeper well (2026-11-12)

**Bilskirnir is the business hall.** Thor's hall *"with five hundred and forty rooms"* — one room for every one who
lives there. In Ymir it is the application where every agent has its own room, its own screen and its work in plain
sight. At the Allfather's word it is **for running the house's business** — and still able to code, research and take
every other errand:

> *"Sessrúmnir are more the developing tool of ymir, and this application will be more about managing the business
> side of ymir, but also capable of coding and every other task we need."*

So the two halls divide the work: **Sessrúmnir** is where Ymir is built; **Bilskirnir** is where the house's business is
run. Bilskirnir's face began as Bot HQ (MIT), dressed in the house cloth the way Rödd is dressed — the colours mapped
onto the cloth, the hearth behind, nothing else repainted. The name stands as a proposal until it is sealed.

**Fulla keeps the hall.** The first agent in Bilskirnir is not a stranger with a default name; it is the machine's own
keeper from the roster. On heimdall that is **Fulla**, who keeps Frigg's casket — *the keeper of the hall's precious
things*. She is a **she**, she answers as Fulla of the Ymir fleet, and the engine under her (Hermes) is her tool, never
her name. Another machine's hall is kept by that machine's own agent.

**Sökkvabekkr is the deeper well.** *"The sunken bench"* — the deep hall where cool waters flow and where Odin and Sága
drink every day while she tells him all that has been. Mímisbrunnr, the well, keeps **what happened**, append-only, the
record. Sökkvabekkr keeps **what is understood** — of the Allfather and of each agent — and tells it back when asked. Its
engine is Honcho, as engram is the well's. It is fed from the well and can always be rebuilt from it; it never writes the
well (plan 260).

The sentences to hold: **Sessrúmnir builds the house; Bilskirnir runs it. The well remembers; Sökkvabekkr understands.**

## Correction (2026-11-12) — Nanna keeps the Bilskirnir hall, not Fulla

The section "Bilskirnir, Fulla and Sökkvabekkr" above says *"Fulla keeps the hall"*. That was wrong for Bilskirnir. The first
agent in the hall is **Nanna**, Ymir's own shipped assistant, the one who answers in Rödd as well. Fulla is the machine
agent that keeps heimdall's computer; she does not live in the hall. Everything else in that section stands: the agent is
a **she**, the engine under her (Hermes) is her tool and never her name, and another machine's hall is kept by that
machine's own agent. The old paragraph is kept as the record of what was believed.

## 2026-11-14 — Kaia is Völundr, the master of the smiths (appended)

The Allfather's word: *"find everywhere we mention Kaia and update so he's the master of the smiths"*, and to the
helm's question of the name, **Völundr**. So the figure this document called **Kaia** — the eye by the well, the
orchestrator who recalls before every dispatch — is **Völundr**, the master of the smiths, who leads the smithy
(**Smíðja**) and dispatches its smiths.

This is one figure, not two. An earlier section split the work between *Kaia* (Ymir-wide orchestration) and *Völundr*
(the smithy's own master); that split is closed. The one who dispatches the smiths is the one who keeps the smithy, so
there is one name and one seat.

The sections above were renamed in place so the document names him truly; this entry is the record of what they said
before 2026-11-14, and the old name is kept here so a reader who knew it can find the figure again. Four identifiers
still carry the old name on purpose, because a caller or a file on disk depends on them:

| Identifier | Why it keeps the old name |
|---|---|
| `hodd/memory/kaia.engram` (and its `-wal` / `-shm`) | the well's store on disk — renaming it would orphan every episode the house remembers |
| `KAIA_MEMORY_URL` | the environment variable a bridge or a script may already set; `VOLUNDR_MEMORY_URL` is read first |
| `SMIDJA_KAIA`, `kaia_tier`, `--kaia`, `--kaia-tier` | the smithy's own tier contract, documented and in use |
| `role: "kaia"` in a chat row | the stored role of every message already written; the chat displays it as Völundr |
| `ENGRAM_AGENT_ID` default `kaia` | the agent name every episode in the well already carries |

## XXXVI. The Halls That Came After — what was built and never told (2026-11-22)

At the Allfather's word: *"we have missed updating the lore on a lot of features we added to Ymir, and a lot of them
are never told anywhere on the homepage."* A measured pass on 2026-11-22 compared the contract's lore table and the 204
feature pages with this document and the homepage. Eleven figures had a working feature and a how-to page but no entry
here; two entries had fallen behind what is now true. They are carved below in the same form as section XXXV — the myth,
then the job — with the how-to page each one is learned from. The homepage carries the same lines.

### Óðrerir — the hall board (built)

*The vessel that holds the mead of poetry, brewed from Kvasir's blood.*

The hall board: the fleet's live board, rewritten every night from what the house actually measured. Learn it in [`docs/features/the-halls-and-their-buttons.md`](features/the-halls-and-their-buttons.md).

### Valaskjálf — the wall of plans and trouble (built)

*Odin's hall, roofed with silver, where Hlidskjalf stands.*

The plans and the trouble on one wall: what every project owes, and the nine things that fail silently, red the moment one breaks. Learn it in [`docs/features/the-trouble-panel.md`](features/the-trouble-panel.md).

### Skírnir — the assistant who goes in his lord's place (built)

*Freyr's messenger, who went in his lord's place and spoke his words — and left the sword behind.*

The Allfather's assistant: answers people while he is away, takes a message, and says honestly when it does not know. It is not the counsellor and cannot act as him. Learn it in [`docs/features/skirnir-the-assistant.md`](features/skirnir-the-assistant.md).

### Hófvarpnir — the one door that tells you (built)

*Gná's horse, the hoof-thrower, that runs over air and sea.*

The one door that tells you what happened: every system that has something to say sends by the same mount, so no event reaches nobody. Learn it in [`docs/features/the-hotline.md`](features/the-hotline.md).

### Víðarr — the defender (built)

*The silent god who avenges Odin at the world's end.*

The defender: closes a door an intruder opened, stops a unit, quarantines a file — and keeps the evidence and the report. Learn it in [`docs/features/the-defender.md`](features/the-defender.md).

### Hnoss — the design smithy (built)

*Freyja's daughter, whose name means treasure.*

The design smithy: prototypes, landing pages, dashboards, decks, images and motion — real files, made on your own machine with your own model. Learn it in [`docs/features/design-with-hnoss.md`](features/design-with-hnoss.md).

### Lögrétta — the council of models (built)

*The law council at the Althing, where the law was set.*

The council of models: several models answer one question, each reads the others and may change its mind, and an arbiter merges them — keeping the disagreements visible. Learn it in [`docs/features/the-council-of-models.md`](features/the-council-of-models.md).

### Þráðr — a real shell in the high seat (built)

*The thread.*

A real shell in the high seat: a live terminal inside Hlidskjalf, your own login shell, where every tool behaves as it does in a terminal window. Learn it in [`docs/features/the-thread.md`](features/the-thread.md).

### Smíðr — the workbench for a guest hand (built)

*The smith.*

The workbench: what a hand from another house is taught before its first branch, and the two guards that catch what a review used to catch too late. Learn it in [`docs/features/the-workbench-for-a-guest-hand.md`](features/the-workbench-for-a-guest-hand.md).

### Hvergelmir — every app in its own home (built)

*The roaring spring in Niflheim, from which every river flows.*

Every app in its own home: each installs from its own repository, updates and rolls back on its own, and never lives inside Ymir's tree again. Learn it in [`docs/features/apps-install-and-update.md`](features/apps-install-and-update.md).

### Hœnir — the seats and their names (built)

*The silent god of counsel, who gave mankind its mind.*

Every machine names its own counsellor. A seat holds the arm — the one live session that may act with the operator's authority — and a task for a machine goes to its one holder. Learn it in [`docs/features/ratatoskr-arm.md`](features/ratatoskr-arm.md).

### Gimlé — now built: one sign-in, every tool (update)

Section XXXV recorded Gimlé as a product and the lesson of Rule 21. It is now the house's built collaboration suite:
The collaboration suite: one Google sign-in opens the board, the documents and the whiteboard; one access list says who belongs where; one MCP door lets every agent work in them as the person who asks. Ymir itself stays engine-agnostic and talks to any board through the board contract
([`docs/features/the-board-contract.md`](features/the-board-contract.md)); Gimlé is one engine that keeps it.

### The decision models — Julia and Kev, now answering (update)

Section XXXV left the naming question for Jev open: an adopted engine keeps its own name. The capability now runs:
The decision models: small judges that answer yes or no with a number, not a paragraph — Julia routes, Kev judges, and the vault asks them before it trusts an answer. The engines keep their names; the capability is Ymir asking a question that wants a verdict, not a paragraph.

### What this section owes the homepage

Every figure here, and every built figure of section XXXV, has a line on the homepage from the same words — so a reader
of the site and a reader of this document meet the same house.



### Móðguðr — the bridge-keeper (built)

*She stands on the Gjöll bridge and asks every passer-by to name himself and answer for it.*

The council's chair and its toughest audit. When a seat says something is done, safe, tested or ready, she asks for the
command that shows it, runs it herself where she may, and refuses rather than believes where she may not. Her card is
`.agents/agents/modgud-auditor.md`.

### Andhrímnir — the cook who feeds the hall from one boar (built)

*Every night he boils Sæhrímnir, and every dawn the boar is whole again, so the whole hall eats from one beast.*

The house's token economist. He finds where an agent house spends tokens it did not need to — what is loaded, repeated
or re-read for nothing — measures each spend and ranks the savings by size, and never cuts what the work needs. His card
is `.agents/agents/andhrimnir-tokens.md`; his skill is `andhrimnir-tokens`; the how-to is
[`docs/features/token-audits.md`](features/token-audits.md).

## XXXVII. The Saga and the Lore Agree — the reforging, the fleet, and the faults in this page (2026-11-24)

At the Allfather's word, after both were read side by side: *"ok. fix it."* The Saga of Ymir
([`docs/lorestory.md`](lorestory.md)) is the book the homepage reads aloud. This document is the naming law. Section
XXXVI already carved the figures the book tells and this page had missed. Three things still disagreed, and this page
carries some faults of its own. They are recorded here; nothing above is rewritten (RULES/06).

### The reforging — what is built, and what is still only named

Section VIII says the gates are re-forged in **Rut-steel**: Rust, NATS, gRPC and libgit2, after
[`docs/ymir-rut.md`](ymir-rut.md). That stays as the record of the first plan. The saga's Chapter Thirteen tells the
newer shape: two steels, each where it is strongest.

| Steel | Where it goes | State on 2026-11-24 |
|---|---|---|
| **Rust** | the core: the agent loop, tools, providers, sessions, approvals — the same core in every face | **decided** (YmirCode ADR 0002, re-affirmed by ADR 0012 on 2026-11-23); the core is **in design**, specified and planned but not yet written |
| **Elixir/OTP**, with Phoenix, Oban and PostgreSQL | a separate control plane for hosted work: tenants, fleets across machines, schedules, the console | **decided** (ADR 0012), in its own repository; **not started**. The saga's *"policies in Ash"* is the house's Elixir habit, not yet a decision of this plan |

**YmirCode** is the first of the new steel: the house's own coding agent and its whole harness, in its own repository
(`zerwiz/YmirCode`). Its shape is one Rust core and three faces — a terminal app (Ratatui), a native desktop app (egui,
no webview) and an Android app (Kotlin and Compose, the core through UniFFI). Every face, and every product built on
it, reaches the core through one versioned protocol, so the core can change underneath without breaking anything on
top. On 2026-11-24 its status is **design**: the specification, twelve decision records and twenty-two plans are
written, and the only code is a terminal UI prototype. The first usable core is plan YC-019.

> [!NOTE]
> The saga says the desktop face is *"a Tauri app"*. YmirCode's decision (ADR 0010) is a native egui app, not Tauri. The
> book is read aloud from recordings, so its sentence stands until the next recording; this line is the correction.

### The fleet — one primary, eight specialists, and the rest are not specialists

Section XXIII's table lists eleven rows, and section XXX says *"eight specialists, one primary"*. The saga names nine:
**Brokk** the counsellor, and the eight specialists **Sindri, Bragi, Huginn, Mimir, Kvasir, Forseti, Snotra and
Galdr**. Both counts are right once the table is read carefully:

- **Rödd** is an application (the voice window), not an agent. **Nanna** is the assistant who answers inside it.
  Neither is one of the eight.
- Cards added since then stand beside the eight; they do not join them. **Móðguðr** (the auditor), **Andhrímnir**
  (tokens), **Víðarr** (the defender), **Skírnir** (the assistant) and **Hnoss** (design) each have a card in
  `.agents/agents/`, and so do the house's keepers (Gróa, Sýn, Vör, Urðr, Frigg and others).

The rule to hold: **the Einherjar are Brokk and the eight. Every other card is a keeper or a craft, named for its own
job.**

### Gimlé — already settled

Section XXXV called Gimlé a product. Section XXXVI already recorded it as the built collaboration suite, which is what
the saga tells. Nothing more is owed here.

### Faults in this page, named so no reader is misled

| Where | The fault | How to read it |
|---|---|---|
| After section XXX | The *Smíðja's Eye* text of section XII is pasted a second time, with its ports and commands | Read section XII; the copy says the same |
| The second **XVII** | Two chapters carry the number XVII: *The Diagnostics and the Brief* and *The Renewal and the Healing* | Both are true; the second is the later one (Gróa and Eir) |
| End of the Garmr section | A literal `\n` is printed on its own line | Ignore it; it is a stray character |
| Section XXIX | The index says *"Total: 21 skills"* and lists 17 | Ask the shelf, not this page: `bash bin/agents/skill-find.sh --list` |
| Sections V and XII | Gjallarhorn *"carrying Ymir to the world"* and the hall ports read as if the halls were public | Since 2026-11-14 the halls are loopback only and no tunnel may point at one (`AGENTS.md`, plan 275 item 30) |

### What the saga still owes

The saga's Chapter Three says *"at the gates of the tree stand the daemons that keep it"* but does not name them. The
seven are in section III's table: Bifrost, Hlidskjalf, Svartalfaheim, Brokk, Utgard, Yggdrasil and Ratatoskr. The
next recording of that chapter should name them.

*Two books, one house: the saga tells it, the lore names it, and where they part, the lore says so plainly.*

## XXXVIII. One Name Everywhere — the map, the lore, the homepage and the code agree (2026-11-25)

At the Allfather's word: *"Who are missing their tools? What have we not mapped out, and what service carries the
wrong name? It must be the same as on the homepage and lore.md."* A naming audit (plan 374) laid this page, the
component map (`.agents/assets/agents/naming.md`), the homepage and the code side by side. Ten choices came out of
it, and he accepted all ten. They are carved here. Nothing above is rewritten (RULES/06); where an older line
disagrees, this section is the one to read.

### Hvergelmir is the news well, and Élivágar carries every app home

Section XXXVI gave **Hvergelmir** to *"every app in its own home"*. The app registry and the repository
`zerwiz/hvergelmir` gave the same name to the news service. One name cannot keep two jobs, so:

- **Hvergelmir** is the **news well**: many streams gathered into one, sorted, and kept.
- **Élivágar** — *the icy rivers that flow out of Hvergelmir and run far from their spring* — is **every app in its
  own home**. Each app installs, updates and rolls back from its own repository, and never lives inside Ymir's tree
  again. Its door is `bin/apps/apps.sh`; its register is `config/app-repos.yaml`.

### Snotra keeps the meeting ear, and Bragi writes the documents

Section XXIII's table names **Snotra** *"the modest — documenter"*. The saga already told the truer thing: Snotra
*"listens to meetings and keeps what was decided"*, and the code agreed — the meeting system in `systems/snotra/`,
the `snotra` door through the gateway, the meeting ladder. So:

- **Snotra** is the **meeting ear**: she hears a meeting, keeps its record, writes the minutes and carries the
  promises. Her card is `.agents/agents/snotra-ear.md`.
- **Bragi** keeps the documenter's craft as well as the marketing words. He already kept `bragi-documents`, and the
  homepage already said he *"writes the words, for people"*.

The fleet is the counsellor and the eight: **Sindri, Bragi, Huginn, Mímir, Kvasir, Forseti, Snotra and Galdr**.

### Skuld keeps what shall be

Section XVI gave **Skuld** the outcome of every branch. The code gave her two more jobs: the tickets and plans behind
the `skuld` door, and the resolver of which machine plays which role. She keeps **what shall be** — the tickets, the
plans owed, the to-do board and each branch's outcome. The role resolver is a fleet fact, and it moved to
`bin/fleet/role.sh`; the old path forwards for one release cycle.

### Heimdall admits by key

Section V and the contract call **Heimdall** the OAuth guard who *"signs every agent's rune of introduction"*. The
login was removed on 2026-11-14, and no code signs a rune yet. What he does is the oldest thing a watchman does: he
**admits an entrant only by the key it carries** — the SSH-key ward, `bin/host/heimdall-*.sh`. Signing each agent's
rune of introduction is **owed**, not built.

### Hermóðr is the gateway

Section V gave **Hermóðr**, who rode to Hel and back, the work of composition — sideways to agents, downward to tools.
No door carried his name, and the body's one MCP door carried none. They are one: **Hermóðr is the gateway**
(`bin/bridge/mcp-gateway.sh`). It fronts the well, the skills, the tickets and the ear; attached it rides to the heart
and back, and dark it serves what it remembers and carries the rest later.

### Three that already worked, now named

- **Bölþorn** — *the giant whose famous son taught Odin nine mighty songs (Hávamál 140)* — is the **skills door**:
  the shelf of skills served to every harness through the gateway.
- **Dellingr** — *the dawn, father of Day* — **grades how fresh a document is** (nýr, eldri, forn, safn) from
  measurable signals only (`bin/records/grade.sh`). He stands under Reginn.
- **Týr** — *the god of law who put his hand in the wolf's mouth so a binding would hold* — is the **tool judge**:
  he checks the tools, skills and docs against the ten Galdr principles (`.agents/agents/tyr-check.md`).

### Mímir plans from the well

Mímir's card says *planner*, and section IV says he speaks from the well. Both stand: **Mímir plans from the well.**
The doors that drink from it and water it (`ymir_recall`, `ymir_remember`) are his.

### Þjazi is retired as a name

The contract named the terminal backend twice, **Þjazi** and **Herdr**. Herdr is the program that runs, and an
adopted engine keeps its own name. Þjazi is retired; the line in section V stays as the record.

### What is built, and what is still only named

| Figure | Before this section | Now |
|---|---|---|
| **Gungnir** (the skill forge) | told as working | **planned** — no door yet |
| **Gunnlöð** (refining a run into a skill) | built (XXXV) | **planned** — no door yet |
| **Kádlín** (the broad slice) | built (XXXV) | **planned** — no door yet |
| **Himinbjörg** (the watchtower) | built here, planned in the map | **built** — the Ward panel in the high seat |
| **Vörðr** (the warden) | built here, planned in the map | **built** — the mends in `bin/ward/harden.sh` |
| **Gladsheim** (the fleet room) | planned here, live in the map | **built** — `bin/room/gladsheim.sh` |

### Who answers for the tools without a figure's name

A tool may keep a function name (RULES/23). What must be true is that one figure answers for it. Every tool of
Ymir's MCP now begins its description with its owner — *Reginn* for the ledger and the shelves, *Mímir* for the
well, *Urðr* for what waits on the Allfather, *Andhrímnir* for what a context holds — and the component map lists the
owner of every unit and container. Two things keep their function names by choice: the hoard's secrets and the model
rail.

### Spelling

Prose uses the Old Norse form — **Hliðskjálf, Mjölnir, Mímir, Útgarðr, Bifröst, Heimdallr, Smíðja** — as the
homepage does. Paths, units and tools stay ASCII, and none is renamed for spelling.

*One giant, one tree, one name for each thing that works in it.*

- **2026-12-17** — Snotra is the meeting agent: the Einherjar table's stale documenter row and
  `snotra-documenter.md` path (plan 374 renamed her to `.agents/agents/snotra-ear.md`, the documenter craft went to
  Bragi) corrected. Utgard's two shapes named in the Seven Gates: the locker and the **box** — a whole computer for
  one run — with the borrowed-host law from `docs/features/utgard-boxes.md` (2026-12-17).

## CHANGE LOG

- **2026-11-14** — Kaia renamed to **Völundr, the master of the smiths**, at the Allfather's word; the document's
  live prose renamed, the change and the kept identifiers recorded above (RULES/06).

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- 2026-11-22 — XXXVI: the halls that came after — eleven figures carved, Gimlé and the decision models brought up to date.
- 2026-11-22 — Móðguðr and Andhrímnir carved: the two built figures the lore had not yet named.
- 2026-11-24 — XXXVII: the saga and the lore agree — the reforging (built vs named), the Einherjar count, and this page's own faults named.
- 2026-11-25 — XXXVIII: one name everywhere (plan 374) — Hvergelmir and Élivágar, Snotra and Bragi, Skuld, Heimdall, Hermóðr, Bölþorn, Dellingr, Týr, Mímir, Þjazi retired, and what is built and what is planned.
