# The phone's desktop door, and the pi key check

## What it is

Two small tools for a phone that runs Ymir under Termux.

**The desktop door.** A Termux phone raises its desktop (Termux:X11 and a desktop inside a proot
Linux) with one script, `start-desktop`, and lowers it with another, `desktop-stop`. The two names
put the verb in opposite places. A third script, `desktop`, ignored its arguments, so `desktop stop`
raised the desktop instead of lowering it.

`bin/host/termux-desktop.sh` is the one door. Installed as `$PREFIX/bin/desktop`, it routes each
verb to the script that does the work:

| You type | It runs |
|---|---|
| `desktop` or `desktop start` | `start-desktop` |
| `desktop stop` | `desktop-stop` |
| `desktop restart` | `desktop-stop`, then `start-desktop` |
| `desktop status` or `desktop --check` | `start-desktop --check` (reports, changes nothing) |
| `desktop --no-gpu` | `start-desktop --no-gpu` (a first word that is a flag means start) |
| `desktop stopp` (any other word) | nothing: it prints the usage and exits 2 |

The installer also links the two missing word orders, so all four names work:
`start-desktop`, `desktop-start`, `desktop-stop` and `stop-desktop`.

**The pi key check.** `bin/pi/pi-auth-check.sh` answers one question: does this machine's pi have a
live credential for its own default model? It names each provider in `~/.pi/agent/auth.json` and
`models.json`, with the kind of credential and its state (set, empty, signed in, expired). It never
prints a key. With `--probe` it makes one real call and names the answer. A refused key and a
provider whose gateway answered 503 look alike in a chat window, but they need different repairs.

## What you need

- For the desktop door: Termux, with `start-desktop` and `desktop-stop` already in `$PREFIX/bin`.
  The door only routes; it does not install a desktop.
- For the key check: `python3`, and `pi` on the path for `--probe`.

## Do it

Seat the desktop door on the phone, from the Ymir tree there:

```sh
bash bin/host/termux-desktop-install.sh
```

It ends with `doors: 5/5 right`. Whatever stood at `desktop`, `desktop-start` or `stop-desktop`
before is kept beside it as `<name>.bak-<UTC stamp>`, never deleted. Running it again changes
nothing. To look without changing anything:

```sh
bash bin/host/termux-desktop-install.sh --check
```

Then use it:

```sh
desktop start
desktop status
desktop stop
```

Check pi's key, and make one call:

```sh
bash bin/pi/pi-auth-check.sh --probe
```

## What you get

From the key check:

| Exit | Line | What to do |
|---|---|---|
| 0 | `probe: ok — <provider/model> answered` | nothing |
| 4 | `credential: MISSING` | add the key through the vault's door, then probe again |
| 5 | `probe: key-refused` | the key is stale: renew it through the vault's door |
| 6 | `probe: provider-unavailable` | the provider's gateway is down ("Inference admission is unavailable", "Account authentication is unavailable"); wait, or pick another model; a new key does not help |
| 7 | `probe: failed` | read the `said:` line, which has any token-like text blotted out |

`--model <provider/id>` checks a model other than the default. The probe runs pi with its extensions
off (`-ne`), so it tests only the provider and the key.

## Where it lives

- `bin/host/termux-desktop.sh`: the door.
- `bin/host/termux-desktop-install.sh`: the installer and `--check`.
- `bin/pi/pi-auth-check.sh`: the key check.
- The tests: `bin/host/tests/test_termux_desktop.sh` and `bin/pi/tests/test_pi_auth_check.sh`,
  run by the gates `termux-desktop` and `pi-auth-check`.
- The Termux install guide: `docs/installations/termux.md`.

## CHANGE LOG

- **2026-12-25** — written with the two tools (plan 461).
