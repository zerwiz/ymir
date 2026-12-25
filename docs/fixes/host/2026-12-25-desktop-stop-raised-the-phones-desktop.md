# `desktop stop` raised the phone's desktop, and a pi 503 looked like a stale key

**Date:** 2026-12-25 · **Component:** host (`bin/host/termux-desktop.sh`, `bin/host/termux-desktop-install.sh`), with pi (`bin/pi/pi-auth-check.sh`) · **Plan:** 461

## What was wrong

**The desktop.** A Termux phone raises its desktop with `$PREFIX/bin/start-desktop` and lowers it with
`$PREFIX/bin/desktop-stop`. The two names put the verb in opposite places, and the third script,
`$PREFIX/bin/desktop`, ignored its arguments. So `desktop stop` **raised** the desktop. Those scripts
lived only on the phone, so no test saw them and nothing in the tree could put them right.

**The pi key.** The phone's pi answered every prompt with HTTP 503:

```
{"type":"server_error","message":"Inference admission is unavailable"}
{"type":"server_error","message":"Account authentication is unavailable"}
```

The second message reads like a bad key, but the provider's gateway was down: the heart's own key
for the same provider stayed valid, and the heart's calls worked again once the gateway recovered.
No tool could read pi's credentials without printing them, or tell a refused key from a gateway
outage, so the only check was to open `auth.json` by hand.

## What was built

- `bin/host/termux-desktop.sh` is the dispatcher that becomes `$PREFIX/bin/desktop`. With no word,
  or `start`, it runs `start-desktop`. `stop` runs `desktop-stop`, `restart` runs both in that order,
  and `status` or `--check` runs `start-desktop --check`. Extra flags pass through, and a first word
  that is a flag means start. Any other word runs nothing and exits 2. It exits 3 instead of looping
  when a routed script is missing or points back at the door.
- `bin/host/termux-desktop-install.sh` seats the door and links `desktop-start -> start-desktop` and
  `stop-desktop -> desktop-stop`. It never touches the two working scripts. Anything that stood in
  a seat is kept as `<name>.bak-<UTC stamp>`, never deleted. A second run changes nothing, and
  `--check` only reports (`doors: N/5 right`).
- `bin/pi/pi-auth-check.sh` names the default provider and model, and each provider's credential
  kind and state, without printing a value. `--probe` makes one `pi -p --no-session -ne` call.
  Its exit says what to do: 5 means the key was refused, 6 means the gateway answered 503 (the
  message names both outage texts), and 7 is any other failure. Any token-like text in the echoed
  excerpt is blotted out.
- Gates `termux-desktop` and `pi-auth-check` (`bin/gates/checks.d/9390-termux-desktop-and-pi-auth.sh`).
- The page `docs/features/phone-desktop-and-pi-check.md`, and two sections in
  `docs/installations/termux.md`.

## The proof

```
$ bash bin/host/tests/test_termux_desktop.sh
44 passed, 0 failed
$ bash bin/pi/tests/test_pi_auth_check.sh
30 passed, 0 failed
$ bash bin/pi/pi-auth-check.sh --probe          # on the heart, against its real files
credential: ok (api_key · set)
probe: ok — opencode-go/deepseek-v4.1-flash answered
```

The desktop test uses a fake Termux prefix whose `start-desktop` and `desktop-stop` only record how
they were called. It proves that `stop` never starts anything, and that each of the four names
reaches the right script once installed.

## What this does not decide

- **Not yet run on the phone.** Its sshd refused the connection while this was built, so the
  installer has not been run there. The phone's own `auth.json` has not been probed, and its
  desktop has not been raised and lowered through the new door. That proof is owed when the phone
  is reachable: `bash bin/host/termux-desktop-install.sh`, `desktop stop`, `desktop start`,
  `desktop status`, then `bash bin/pi/pi-auth-check.sh --probe`.
- The phone's hand-made `desktop` may already have been rewritten there (its runbook says so, dated
  2026-12-16). The installer keeps that copy as a `.bak-` file and puts the tested door in its place.

## CHANGE LOG

- **2026-12-25** — written with the change (plan 461).
