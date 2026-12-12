# Bilskirnir — the business hall

## What it is

Bilskirnir is the hall of many rooms. Every agent has its own room, its own screen, and its work in plain sight. You
give an agent an errand and watch it forge.

It is the house's **business** hall: running the house's business, and still able to code, research and take every
other errand. Sessrúmnir stays the developer's seat. The first agent who answers is **Nanna**, Ymir's own assistant;
a user who wants another name sets `fleet.assistant` in their own roster.

It opens in its own Electron window, like the other Ymir apps, and fits every screen from a phone to a wide desktop.

## What you need

- Ymir installed. The install step `bilskirnir` runs `~/.local/share/ymir-apps/bilskirnir/current/setup.sh` for you, and Gróa runs it again after
  every update.
- `hermes` on your PATH, so Nanna can answer. Without it the hall still opens, and Nanna stays silent.
- An `electron` binary for the window: a system package (`/usr/lib/electron*`) or `npm` electron. Without it, open
  the hall in a browser.
  Installed in its own home, the hall carries its own Electron (`43.8.9`), placed by `install.sh`.
- A model provider you can reach: anything you already have is found for you, and you choose it in **Settings ›
  Models** ([choose a model](bilskirnir-choose-a-model.md)). No pi needed.
- The model rail reachable (the rail key is read from `~/.pi/agent/auth.json`).

## Do it

```bash
apps/bilskirnir/start.sh             # raise the hall and open the window
apps/bilskirnir/start.sh --check     # what is up, change nothing
apps/bilskirnir/start.sh --stop      # lower what start.sh raised
apps/bilskirnir/start.sh --headless  # no window: open http://127.0.0.1:8787 in a browser
apps/bilskirnir/start.sh --dev       # the face from Vite, with hot reload
apps/bilskirnir/setup.sh --check     # is the install current?
```

`start.sh` raises the pieces in the one order that works: setup, Nanna's gateway, the face, the server, and then the
window. A piece that already answers is kept, never restarted. `--stop` lowers only what `start.sh` itself raised.

The launcher entry **Bilskirnir**, with the bronze Ymir mark, is seated by install and refreshed by every Gróa update wherever a desktop exists. Open it from the app launcher like the other halls.

## On every screen

| Width | What you see |
|---|---|
| wider than 1180 px | three columns: the rooms, the chat, the details |
| 861 to 1180 px | the details slide over the chat; tap the veil or press Escape to close them |
| 601 to 860 px | the rooms become a drawer, opened by the button at the top left of the chat |
| 600 px and under | one column, the chat first; the composer stays above a phone's home bar |

`node ~/.local/share/ymir-apps/bilskirnir/current/tests/screens.mjs <url> <out-dir> <label>` photographs the four proof sizes in a real Chromium.
It fails when the page scrolls sideways or the composer leaves the screen.

## Settings

| Setting | Where | Default |
|---|---|---|
| `PORT` | `~/.local/share/ymir-apps/bilskirnir/current/.env` | `8787` |
| `BILSKIRNIR_HERMES_PORT` | the environment, read by `setup.sh` | `8649` (was `8642`, Hermes's own default; see the 2026-11-19 entry below) |
| `BILSKIRNIR_MODEL` | the environment, read by `setup.sh` | unset: your choice on Settings › Models, else the first allowed model found |
| `BILSKIRNIR_MODEL` | the environment, read by `setup.sh` | `qwen3.6-35b-a3b@q4_k_xl-mtp` |
| `BILSKIRNIR_WEB_PORT` | the environment, read by `start.sh --dev` | `5173` |
| `BILSKIRNIR_ELECTRON` | the environment, read by `start.sh` | probed |
| `BILSKIRNIR_DESKTOP` | the environment, read by `setup.sh` | `1` (seat the launcher entry) |

## Limits

- Hosting it on another machine needs a login. The local mode has no sign-in and binds loopback only (plan 259).
- The agents' computers still come from Orgo until the house's own desk replaces it. Without `ORGO_COMPUTER_ID` the
  details say that no computer is set up yet.
- Voice still runs through Bot HQ's cloud voice; the road is Rödd's voice.

## If it does not work

- **"The hall is silent" in the window.** The server did not answer. Run `~/.local/share/ymir-apps/bilskirnir/current/start.sh --check`, then read
  `~/.local/share/ymir-apps/bilskirnir/current/data/run/server.log`.
- **Nanna says nothing.** Her gateway is down. `start.sh --check` names it; read `data/run/gateway.log`.
- **The install row says stale.** Run `~/.local/share/ymir-apps/bilskirnir/current/setup.sh` and read its lines. Eir's `bilskirnir` surface
  reports the same.

## CHANGE LOG

- **2026-11-12** — first written: every screen, its own window, install and Gróa, the house's words.
- **2026-11-12** — the launcher entry is named Bilskirnir and rides the house's desktop road.
- **2026-11-12** — the model is chosen on Settings › Models, and `setup.sh` no longer needs pi ([choose a model](bilskirnir-choose-a-model.md)).
- **2026-12-11** — council fix-first 10: paths corrected to where the files are now.

## 2026-11-19 — where the hall lives now

Bilskirnir has its own repo, `zerwiz/bilskirnir`, and installs into its own home with `bin/apps/apps.sh install bilskirnir`
(Gróa's update installs it on every heart and dev seat that lacks it). Commands above that start `apps/bilskirnir/` now <!-- stale-ok: the old folder, named to say where it went -->
run from that home (`~/.local/share/ymir-apps/bilskirnir/current/`); the launcher and `ymir-app bilskirnir` find it there.
Its data home did not move.

## 2026-11-19 — its own Electron, and its gateway off Hermes's port

The first install into the apps home showed two faults on a dev machine.

- **The window had no Electron.** In Ymir's tree it borrowed another app's. It now declares its own (`43.8.9`), and
  `install.sh` places the runtime. `install.sh --check` fails by name when it is missing.
- **Nanna's gateway wanted `8642`**, which is Hermes's own default. Where you run your own Hermes too, `start.sh`
  refused to raise the hall. The default is now `8649`. A data home seated before this keeps `8642`. To move it, set
  `API_SERVER_PORT=8649` in `$YMIR_HOME/bilskirnir/data/engines/nanna/.env` and
  `HERMES_URL=http://127.0.0.1:8649` in `$YMIR_HOME/bilskirnir/.env`, then run `stop.sh` and `start.sh`.

Fix notes: `docs/fixes/bilskirnir/2026-11-19-the-window-carries-its-own-electron.md` and
`docs/fixes/bilskirnir/2026-11-19-the-gateway-leaves-hermes-default-port.md`.

## 2026-11-28 — the hall sees the house, asks before it changes, and keeps its chats

These arrive with the hall's release that carries them. Its fix notes are in the hall's own repository, `docs/fixes/`.
Where this section differs from *What you need* and *Limits* above, this section holds: no model rail key and no local
model are required, and another device can sign in.

| Where | What you can do |
|---|---|
| **The house** (sidebar) | see who holds the arm and every seat on this machine; send a figure out on a task |
| an approval card | allow or refuse a send-out or any change through the house tools; both are asked every time, and a notice reaches you through `bin/notify` |
| **Doors** (sidebar) | see which doors answer, what goes missing without each, and the command that raises it |
| **Errands** | see the home's open to-do under the hall's own errands |
| the chat menu, **Past conversations** | open and search earlier conversations, export one as a file, write one line of it to the well |
| the composer | switch thinking off for the open conversation |
| Agent settings, **Tools** | choose each agent's tools; a new agent starts without a shell and files |

**Your chats and memory stay.** The hall opens the same data home however it is started. If a second hall was made
earlier, the start names it, and `~/.local/share/ymir-apps/bilskirnir/current/scripts/hall-merge.py <from> <into>` shows what it would bring in; add `--apply` with
the hall stopped.

**On a phone.** Put your private network's HTTPS proxy in front of the hall's port, set `BILSKIRNIR_PUBLIC_URL` in the
hall's `.env`, start it again, and run `~/.local/share/ymir-apps/bilskirnir/current/scripts/phone-link.sh`. The hall refuses to start if no-sign-in mode would
listen beyond the machine.

**Not covered yet.** The `ymir`, `well`, `skuld` and `bolthorn` tool doors and an agent's own `terminal` and `file`
tools do not raise a card. A running errand has no live card yet.
