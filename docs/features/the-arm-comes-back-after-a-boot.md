# The arm comes back after a boot

## What it is

The **heart** is the machine that keeps the primary agent, the **arm**, always standing. After a reboot
the arm seats itself: pi in a herdr workspace named `arm`, holding the session lock, connected to its
Telegram channel. If it is lost, it is seated again.

Every other machine in the fleet watches the heart from outside and writes to you when the arm breaks.

| Your setup | What this machine gets |
|---|---|
| one machine, no fleet | the arm (`ymir-arm.service`). There is no watcher, and it says so |
| the fleet's heart | the arm (`ymir-arm.service`). The watcher never runs here |
| any other machine | the watcher (`ymir-arm-watch.timer`), every 10 minutes |

## What you need

- Linux with a systemd user manager. On the heart, Linger, so it rises with nobody logged in.
- On the heart: `herdr` and `pi`. For the channel, pi's Telegram seat configured once.
- On a watching machine: ssh to the heart without a password prompt, and a Telegram seat of its own (or
  the notify door's credentials).

## Do it

The installer does this. To do it by hand, or after a machine changed its role:

```bash
bin/fleet/role.sh is-heart        # which side is this machine, and why
bin/seat/arm-seat.sh install      # seat and enable this side's unit
```

Start the arm now instead of at the next boot. Close your own primary session first, because the arm
never takes the lock or the channel from a live session.

```bash
systemctl --user start ymir-arm.service
bin/seat/arm-seat.sh status
journalctl --user -u ymir-arm -n 40
```

Stop it. Stopping the unit stops the supervision; the pi pane stays until you close it.

```bash
systemctl --user stop ymir-arm.service
```

Try the watcher's message road:

```bash
bin/seat/arm-watch.sh test
bin/seat/arm-watch.sh check
```

## Limits

- **A real reboot has not been proved yet.** The behaviour is tested with stand-ins.
- While the unit runs, closing the arm's pi or disconnecting its channel brings it back within minutes.
  Stop the unit first.
- After four failed starts in 15 minutes the unit stays failed. Start it again by hand.
- A session that holds the lock or the channel is never robbed. The arm then refuses, and says who holds it.
- The arm is pi only.
- Each watching machine writes its own message, so two watchers send two.
- The watcher sees nothing while its own machine is off.

## If it does not work

| The line you see | What it means |
|---|---|
| `skip — not the heart` | the fleet registry names another machine |
| `the channel is held by another live session` | disconnect that session, then start the unit |
| `the session lock is held by another live session` | end that session, then start the unit |
| `pi runs but the channel did not connect` | run `/telegram-connect` in the arm's pane and read what it says |
| `the heart cannot be reached or its status tools failed` | check ssh to the heart, and that its pin is current |

## CHANGE LOG

- **2026-11-28** — the page was written for the change that made it true (plan 392 step 1).
