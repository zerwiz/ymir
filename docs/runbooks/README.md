# Runbooks

Task-oriented guides for operating a Ymir home. Each is written for the
operator, not just the maintainer.

```
runbooks[21]{file,subject}:
  "models.md","choose models per agent; local (llama.cpp) vs hosted; per-machine overlays"
  "agents.md","Eindri profiles: where they live, how to add/run/dispatch one"
  "agent-permissions.md","set what each agent may do — the bash gap and recommended postures"
  "updates-and-migrations.md","update the runtime; heal old homes (bin/engine/ymir-migrate.sh)"
  "secrets-and-hoard.md","Hodd: secrets by path, secret-guard, rotation + history scrub"
  "worktrees-isolation.md","Yggdrasil worktrees: isolated by default, --main opt-out, see them in Hlidskjalf, merge"
  "a2a.md","Ratatoskr — talk between agents over A2A: engine, MCPs, addressing, injection, registration"
  "realm-onboarding.md","onboarding a realm/tenant"
  "runtime.md","the pinned checkout, the deploy verb, the ward — a deployment is a version, not a copy"
  "harnesses.md","which harnesses Ymir knows (pi · opencode · claude · codex · cursor · grok · kimi · muse · zed), what each accepts, where each stores history"
  "platforms.md","Linux · macOS · Windows, the installers, the portable verbs, and the ratchet that keeps the debt falling"
  "gates-and-wards.md","what the wards refuse, how to add one, and what to do when one is red"
  "add-an-app.md","add an app to Ymir: the release, the one launcher command, the rune, both machines"
  "send-an-eindri.md","send a worker: the project resolved to this machine's clone, the worktree in its own repository, the bearings every brief carries, and what the worker owes back"
  "deliver-across-the-fleet.md","deliver work across the fleet: a worker's branch and handoff packet, the helm's check, the heart's reviewer merges"
  "send-an-eindri.md","send out an Eindri: the brief and its fixed core, a herdr seat per errand, the stamped send door, one gathered PR"
  "loops.md","the three loops: in (the operator prompts), near (the fleet works, then waits for the seal), out (upkeep on a timer), and how to move a task outward"
  "factories-and-swarms.md","how many agents a task gets: helm, Eindri, team, tiny factory, fleet; how to raise each, how a team is recorded"
  "agents-and-models.md","figures, harnesses, the agents.yaml lanes, local rails and online models, and how a figure gets its model"
  "uis.md","every UI, what it is for and its door: Hlidskjalf, Óðrerir, Sessrúmnir, Smíðja, Bilskirnir and the Gimlé surfaces"
  "desktop-screen.md","the screen door for both operating systems: Omarchy (Hyprland) and Ubuntu (GNOME Wayland / X11), and what each can do"
```

Related: `.agents/skills/galdr-ymirsystem/assets/installation.md` (first setup),
`.agents/skills/galdr-ymirsystem/assets/registry.md` (inventory).

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-11-13** — `add-an-app.md` added to the shelf (plan 275).
- **2026-11-14** — `send-an-eindri.md` added: the errand road (plan 291 rows 5 and 25).
- **2026-11-14** — `send-an-eindri.md` added to the shelf (plan 275 item 31).
- **2026-11-14** — `deliver-across-the-fleet.md` added to the shelf (plan 275).
- **2026-12-10** — four runbooks added: `loops.md`, `factories-and-swarms.md`, `agents-and-models.md`, `uis.md`; the table's row count corrected.
- **2026-12-18** — `desktop-screen.md` added: the screen door for Omarchy and Ubuntu (plan 455); rows 20 → 21.
