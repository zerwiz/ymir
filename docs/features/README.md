# Features — how to *use* Ymir

Plain-language, task-first guides for the person running Ymir (the Allfather):
**what a feature is, what it gives you, and the exact commands** — not a spec for
the agents building it. If you are looking for how something is *built*, read the
code and its Galdr asset; if you are looking for how to *use* it, you are here.

**One file per feature.** A feature that ships without a page here is not finished.
Agents: any change that adds or changes a user-facing feature **must** add or update
its page here in the same change (see `AGENTS.md` → *Feature how-tos*).

| Feature | Page |
|---|---|
| Loop breakers: a loop that repeats itself or spends too much stops | [loop-breakers.md](loop-breakers.md) |
| Unlock the vault (Hnitbjörg) with your phone | [unlock-the-vault-with-your-phone.md](unlock-the-vault-with-your-phone.md) |
| The TUI frame check (`pi` renders inside the terminal) | [the-tui-frame-check.md](the-tui-frame-check.md) |
| The outbound gate (nothing leaves until you have read it) | [the-outbound-gate.md](the-outbound-gate.md) |
| The never-say guard (what must never leave, stopped precisely; not yet wired) | [the-never-say-guard.md](the-never-say-guard.md) |
| Borrow a mailbox grant (a letter leaves when the grant is on another seat) | [borrow-a-mailbox-grant.md](borrow-a-mailbox-grant.md) |
| The collaboration doors (who is with us, and how far) | [the-collaboration-doors.md](the-collaboration-doors.md) |
| Rödd's voice everywhere: one engine for every seat, a phone that speaks Kokoro, conversations that continue | [rodd-voice-everywhere.md](rodd-voice-everywhere.md) |

**Built 2026-12-15:**

- Replay a stuck pull-request step — release a stale judge claim, clear a void and re-seat the judge once:
  [replay-a-stuck-pr-step.md](replay-a-stuck-pr-step.md)

**Built 2026-12-14:**

- A second forge — pull requests on Forgejo, chosen by the repository's remote:
  [a-second-forge.md](a-second-forge.md)

**Built 2026-12-14:**

- The power-cap door — a machine's CPU power limit set from the home, watched by Eir, named by the governor when the box is hot:
  [the-power-cap-door.md](the-power-cap-door.md)

**Built 2026-12-12:**

- Local CI — private pull requests get a free `local-ci` commit status from the heart, and the seal counts it:
  [local-ci.md](local-ci.md)

**Built 2026-12-11:**

- The House gate — extend the house from Hlidskjalf: skills on every shelf (and, as they land, instructions,
  plugins, MCP connections, harness CLIs, snippets and themes): [the-house-gate.md](the-house-gate.md)

**Built 2026-11-28:**

- Search the web and read pages without wasting tokens — highlights only, capped and cached, with your own provider:
  [web-search-and-extraction.md](web-search-and-extraction.md)

**Built 2026-11-25:**

- The gate pack — every app repository carries Ymir's own secret, personal-data, identity and vault gates, and Eir
  shows which are current: [gate-pack.md](gate-pack.md)

**Built 2026-11-20:**

- The board contract — Ymir talks to any board through one contract, and Plane lives with Gimlé:
  [the-board-contract.md](the-board-contract.md)

**Built 2026-11-11:**

- Your agents load Ymir from the runtime, in every folder — every harness root names the pinned runtime, never a
  working tree, and pi's root carries ro · todo · open-editor and its packages:
  [roots-load-the-runtime.md](roots-load-the-runtime.md)

**Built 2026-11-10:**

- The well door for every harness — one MCP set for pi, opencode, Claude, Cursor, Codex and Hermes, and
  Claude Code loads the project's AGENTS.md: [the-well-door-for-every-harness.md](the-well-door-for-every-harness.md)

**Newest doors** — built 2026-11-17, catalogued the same day:

- Three weekly passes — the mail balance, the pin's distance, the tunnels' uptime: one row a week and a
  word only when the week is not clean: [three-weekly-passes.md](three-weekly-passes.md)
**Newest door** — built 2026-11-15, catalogued the same day:

- The plans, as data — every shelf the project registry names, read once, and a plan is done only on
  evidence: [the-plans-as-data.md](the-plans-as-data.md)

**Newest doors** — built 2026-11-12, catalogued the same day:

- Every service and app runs from the pinned runtime, from the first install — one register, one writer:
  [every-service-runs-from-main.md](every-service-runs-from-main.md)
- Bilskirnir, the business hall — every agent in its own room, in its own window, on every screen:
  [bilskirnir.md](bilskirnir.md)
- An update finishes the installs — Gróa mends the safe surfaces after the check, and the last line says
  `whole` or names what is owed: [an-update-finishes-the-installs.md](an-update-finishes-the-installs.md)
**Newest doors** — built 2026-11-12, catalogued the same day:

- Every service and app runs from the pinned runtime, from the first install — one register, one writer:
  [every-service-runs-from-main.md](every-service-runs-from-main.md)
- Bilskirnir, the business hall — every agent in its own room, in its own window, on every screen:
  [bilskirnir.md](bilskirnir.md)

**Earlier doors** — built 2026-11-09, catalogued the same day:

- The agent's own context budget — how much room is left before compaction:
  [the-context-budget.md](the-context-budget.md)
- Rödd's hands — the voice reaches the arm, herdr, the seats and the calendar:
  [rodd-the-hands.md](rodd-the-hands.md)
- Every message opens something — or says in its title that it cannot:
  [every-message-opens.md](every-message-opens.md)
- Honest reports and unanswered questions — a "done" is checked, a waiting worker is heard:
  [honest-reports-and-questions.md](honest-reports-and-questions.md)

**Earlier doors** — built 2026-11-04, catalogued the same day:

- The records shelf — plans, notes, headers, grades, placement, and the weaver:
  [the-records-shelf.md](the-records-shelf.md)
- The seats and the arm — where the work is, the hall in one read, who can be woken:
  [the-seats-and-the-arm.md](the-seats-and-the-arm.md)
- The helm knows itself — who holds it, what for, which machine, which pin; Rödd on the pin:
  [the-helm-knows-itself.md](the-helm-knows-itself.md)
- Fleet roads — how seats reach each other, the hand's userspace road, and the red row for a missing road:
  [fleet-roads.md](fleet-roads.md)
- Build a fleet — the home, each machine by role, the arm-holder checklist, and how two fleets speak:
  [build-a-fleet.md](build-a-fleet.md)
- Telegram across the fleet — a bot per machine, and the road between them:
  [telegram-across-the-fleet.md](telegram-across-the-fleet.md)
- One Telegram bot per machine, read by the arm holder:
  [telegram-one-bot.md](telegram-one-bot.md)
- The home push door — named paths only, never `-A`:
  [the-home-push-door.md](the-home-push-door.md)
- One Ymir skill in every root — the index of every skill, by path:
  [one-ymir-skill.md](one-ymir-skill.md)

## The shape of a page

- **What it is** — one paragraph, no jargon.
- **What you need** — hardware, packages, prerequisites.
- **Do it** — the exact commands, in order, each with what you should see.
- **Notes & limits** — the honest caveats.
- **If it does not work** — the common failures and their fix.

Voice files on Windows and WSL: [voice-files-on-windows.md](voice-files-on-windows.md).

Talk to Skírnir in Hlidskjalf: [talk-to-skirnir.md](talk-to-skirnir.md).

No helm, no errand — the seat door refuses a worker with no live arm, and the arm and Rödd run the pin: [no-helm-no-errand.md](no-helm-no-errand.md).

The private home has one writer, the heart; every other machine keeps a backup: [the-home-lives-on-the-heart.md](the-home-lives-on-the-heart.md).
A capped model lane holds the errand instead of killing it: [capped-lanes-hold-the-errand.md](capped-lanes-hold-the-errand.md).

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-12-12** — an Eindri: added *Local CI* under *Built 2026-12-12*.
- **2026-12-14** — an Eindri (`sindri-finish-the-governor-powe-44e56cf7`): added *The power-cap door* under *Built 2026-12-14*.
- **2026-12-25** — Hœnir (errand `plan451-build`): added the Rödd voice-everywhere page to the table.
