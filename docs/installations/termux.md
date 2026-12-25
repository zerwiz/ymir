# Termux / Android — the phone as a `hand`

A phone is not a small `dev`. `bin/fleet/role-lib.sh` names the shape plainly:

```
h = heart (the record) · f = forge (models/GPU) · d = dev (a full body) · n = hand (phone)
```

`components_for hand` returns **`core` alone** — no `record`, no `well`, no `web`, no
`mesh`. A phone holds the **harness** (pi and its Ymir extensions), the **sync** (the
private hoard), and the **door** to the heart's services. It never folds the record.

This page is the Termux path. It exists because three desktop assumptions break on
Android — and because each one now has a guard in the code rather than a workaround in
someone's shell history.

## What Android breaks, and where it is fixed

| Break | Error | Fix |
|---|---|---|
| npm's engine gate | `EBADPLATFORM … wanted {"os":"linux,darwin"} (current: {"os":"android"})` | `package.json` now lists `android`; `install.sh` also forces it |
| `bun` | bun's installer skips Android | `step_prereqs` provisions `bun` only for `dev`; a `hand` never asks (bun *does* publish a `bun-linux-aarch64-android` asset — unverified on Termux) |
| `engdbram` needs `sqlite-vec` | `ResolutionImpossible … no matching distributions: sqlite-vec` | a `hand` reaches the heart's well as a door; `YMIR_ENGRAM_LOCAL=1` opts into a source build |
| no systemd / no `loginctl` | `USER: unbound variable` under `set -u` | `step_autoboot` skips cleanly and never dereferences `$USER` |

## Install

The one-liner detects Termux and does the right thing — forces the npm install past the
engine gate, and runs the first setup as `--role hand`:

```sh
curl -fsSL https://raw.githubusercontent.com/zerwiz/ymir/main/install.sh | bash
```

Non-interactive / already have the tree:

```sh
npm install -g @zerwiz/ymir --force          # --force is the engine gate
export YMIR_HOME="$HOME/ymir-home"           # the private hoard (git clone)
bash bin/engine/ymir-install.sh --role hand --yes
```

## The hoard on a phone

The private data root is a git repo (`$YMIR_HOARD`), cloned once:

```sh
git clone git@github.com:zerwiz/ymirhome.git "$HOME/ymir-home"
export YMIR_HOME="$HOME/ymir-home"   # source "$YMIR_HOME/env.sh"
```

`.git-credentials` or the `gh` credential helper seat the auth. Secrets
(`hodd/secrets/platform.env.age`) are **age**-encrypted — the key is `hodd/secrets/age.key`.

## The doors — MCP over SSH

pi reads user-level servers from `~/.pi/agent/mcp.json`. The heart's gateway and well
are **localhost-only**, so a hand reaches them through an SSH tunnel, never a LAN IP:

```
# ~/.ssh/config
Host heart
  HostName 192.0.2.103
  User operator
  LocalForward 8316 127.0.0.1:8316     # gateway: well · bolthorn · skuld
  LocalForward 4602 127.0.0.1:4602     # the well bridge (engram)
  ServerAliveInterval 30
```

```json
{
  "mcpServers": {
    "well":     { "url": "http://127.0.0.1:8316/mcp/well" },
    "bolthorn": { "url": "http://127.0.0.1:8316/mcp/bolthorn" },
    "skuld":    { "url": "http://127.0.0.1:8316/mcp/skuld" },
    "firecrawl":{ "command": "npx", "args": ["-y", "firecrawl-mcp"] }
  }
}
```

## The pi extensions — the harness a phone owes

`$YMIR_ROOT/.pi/extensions/` is the one home (`valknut-load.sh` deploys nothing; pi
auto-discovers the project tree). A phone is seated only when the extensions load without
a tool-name conflict — an extension present in **both** the project tree and
`~/.pi/agent/extensions/` registers twice and pi exits.

```sh
bin/seat/valknut-load.sh --pi       # seat the record; removes any global duplicate
bin/seat/valknut-load.sh --check    # prove the deployed tree is the repo's
```

## What a `hand` does not install

`bun` (no build), the visualizer, the local model rail, the web surfaces, `record`, and
`mesh` — all withheld by the role table. Serve them on the heart; reach them over the
tunnel.

## The well, if it must be local

`sqlite-vec` publishes no `aarch64-android` wheel and no sdist, so the local well engine
is an explicit opt-in. With Termux's `clang`/`cargo` present:

```sh
YMIR_ENGRAM_LOCAL=1 bin/engine/prereq-ensure.sh engram
```

Build `sqlite-vec` from source (`github.com/asg017/sqlite-vec`), then
`pip install --user --break-system-packages --no-deps engdbram` plus its remaining deps,
and verify `python3 -c 'import engram'`.

## The desktop door

A phone that raises a desktop (Termux:X11 and a desktop inside a proot Linux) has two scripts for
it, `start-desktop` and `desktop-stop`. Seat one door over them, so every verb goes to the right one:

```sh
bash bin/host/termux-desktop-install.sh          # seats $PREFIX/bin/desktop and the two aliases
desktop start | stop | restart | status          # status is the same as --check
```

`desktop-start` and `stop-desktop` are linked beside the two scripts, so either word order works.
An unknown verb runs nothing and exits 2. The whole page: `docs/features/phone-desktop-and-pi-check.md`.

## Is pi's key live?

When pi on the phone answers with an error, check its key before changing anything:

```sh
bash bin/pi/pi-auth-check.sh --probe
```

It names each provider's credential and never prints a key. Exit 5 means the key was refused:
renew it. Exit 6 means the provider's gateway answered 503 (for example "Inference admission is
unavailable"): the key is not the fault, and a new one will not help.

## Verify

```sh
bash bin/host/termux-desktop-install.sh --check          # doors: 5/5 right
bash bin/pi/pi-auth-check.sh --probe                      # probe: ok
bin/fleet/role.sh resolve --host "$(hostname -s)" --why   # hand  registry
bash bin/engine/ymir-install.sh --role hand --check       # no bun / docker WARN
pi mcp list                                               # the doors
git -C "$YMIR_HOME" status -sb                            # the hoard syncs
```

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-12-25** — plan 461: added *The desktop door* and *Is pi's key live?*, and two lines to *Verify*. Why: `desktop stop` raised the phone's desktop, and a pi 503 could not be told from a stale key.
