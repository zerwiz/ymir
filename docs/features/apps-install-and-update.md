# Apps — every app in its own home (Élivágar): install, update, roll back

> **The name (2026-11-25, plan 374):** this system is **Élivágar**, the rivers that flow out of one spring and run
> far from it — each app its own river. **Hvergelmir** is one of the apps (the news service), not this system.

## What it is

Each of Ymir's apps (Smíðja, Bilskirnir, Sessrúmnir, Óðrerir, Rödd, Hvergelmir) is moving to its own repo. Once installed, an app lives in **its own home**, never inside Ymir's `apps/` folder:

```
~/.local/share/ymir-apps/<app>/
  repo/              the app's clone
  releases/<sha>/    one built copy per update
  current            the release that runs
  previous           the one before it, for a rollback
```

One command, `bin/apps/apps.sh`, installs, updates, checks and rolls back every app. Hliðskjálf stays inside Ymir.

## What you need

- Ymir, with `git` and `python3`;
- for each app: its own repo carrying the app contract (`app.yaml` and `install.sh`). Until an app's move lands, it still lives in Ymir's tree, and `apps.sh` says **legacy** for it and installs nothing.

## The commands

| Command | Does |
|---|---|
| `bin/apps/apps.sh list` | Every app, with its kind, where it runs from (`dev`, `home`, `legacy`), and its `current` and `previous` releases |
| `bin/apps/apps.sh install <app>` (or `--all`) | Clones the app into its home and builds its first release |
| `bin/apps/apps.sh update <app>` (or `--all`) | Fetches, builds a new release, runs the app's own check, and switches to it only when the check is green |
| `bin/apps/apps.sh check` | Runs each installed app's own check |
| `bin/apps/apps.sh preflight [<app>|--all]` | Starts the app's real runtime in a throwaway profile and names the first refusal: `runtime download`, `AppArmor`, `userns` or `GPU flags`. `install` and `update` run it before flipping and refuse a release that fails it |
| `bin/apps/apps.sh walls` | Asks whether a shadow room can be walled here (bwrap with a user namespace, in a throwaway profile). Files the verdict at `$XDG_STATE_HOME/ymir/room-walls.json` (`walled` or `unwalled`, the refusal, `needs_you`, and the one-time command for AppArmor) and exits 1 when unwalled. A room is checked before it is given work; an unwalled room is not run in shadow and its verdict is what the Needs-you page shows |
| `bin/apps/apps.sh apparmor` | Renders the one AppArmor profile for Electron and bwrap (apps home, the pin's releases and `bwrap`); `--check` reports whether the seated profile covers all three |
| `bin/apps/apps.sh rollback <app>` | Switches `current` and `previous` |
| `bin/apps/apps.sh remove <app> --yes` | Removes the releases and the clone. Your app data and settings stay |
| `bin/apps/app-path.sh <app>` | Prints where the app runs from. `--list` prints every app |

Gróa's update (`/updateymir`) runs `apps.sh update --all` after Ymir's own update. Eir's `apps` surface runs `apps.sh check`, `apps.sh preflight --all` and `apps.sh apparmor --check` and `apps.sh walls` every night.

To work on an app from your own checkout, set `YMIR_APP_<NAME>_DIR=/path/to/checkout` and every Ymir script will use it.

## Limits

- An update never switches to a release whose check is red. The app stays on the release it was on.
- While you are in a call, an update builds but does not switch or restart anything. It switches on the next update after the call.
- Ymir keeps the last three releases of each app.
- When an app's service is one Ymir writes (the smithy's viewer, `smidja.service`), installing or updating the app rewrites that service to run from the app's own home and restarts it. Only a service this machine already runs is touched.
- `YMIR_APPS_HOME` moves the apps home. A home inside Ymir's `apps/`, or inside the release folder your apps run from, is refused.
- App data and settings live in `~/.local/state/<app>` and `~/.config/<app>`. They are never inside a release, so no update, rollback or removal touches them.

## If it does not work

- **`legacy` for an app**: it has not moved to its own repo yet, so it still runs from Ymir's tree. That is expected until its slice lands.
- **`red` after an update**: the new release failed its build or its check. `current` is unchanged, and the line says why.
- **`built, waiting`**: you were in a call. Run `apps.sh update <app>` again afterwards.
- **The app's service still runs the old copy**: run `bin/fleet/fleet-ensure.sh unit <service>` (for example `unit smidja`), then `systemctl --user restart <service>.service`.

## A desktop app over a hall page

Rödd and Bilskirnir can open the hall's live page in their own window, with a kept sign-in. Install the app as usual,
then copy its `desktop.properties.example` to `~/.config/<app>/desktop.properties` and name the hall.

On Ubuntu an Electron window needs one root step, once for all apps and for bwrap: `bin/apps/apps.sh apparmor` renders the one profile and prints the `sudo cp … && sudo apparmor_parser -r …` command. The installer's `apparmor` step seats it when it has non-interactive sudo and otherwise names the command.

## CHANGE LOG

- **2026-11-19** — written with Slice 0 of the split: the apps home, the resolver, the door, the contract.
- **2026-11-19** — appended: an install or update moves a Ymir-written service onto the app's home.
- **2026-12-14** — kvasir (errand rodd-desktop-app): added the hall window and the sandbox step.
- **2026-12-15** — kvasir (errand fix-plan-446): added `preflight` and `apparmor`, install/update preflight refusal, and the profile covering the pin and bwrap.
- **2026-12-25** — Hœnir (errand plan446-apps-start): added `walls`, the room-wall check and its Needs-you verdict, and Eir's nightly run of it (plan 446 item 3).
