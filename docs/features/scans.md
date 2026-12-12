# Scans — what the house already measures, on one page per seat

## What it is

**Scans** is a page in Hlidskjalf (the rail's *Scans* gate). Each scan is a view. It reads what the house already
measures and puts it on one page per seat. Every finding carries its severity, the file or port it is about, the
remedy in words, the command that mends it, and the command that looks closer. The page never runs a mend. You copy
the command and run it yourself.

| Scan | Reads | Command |
|---|---|---|
| **Security** | the ward: the audit, Vörðr's report, the host watch, the box watch, the watchtower | `bin/ward/security-view.py read` |
| **Repeated work** | past sessions (the session scanner and the session index) and the errand reports | `bin/records/loop-scan.py read` |
| **Malware** | the places miners, stealers and hijackers live and start from | `bin/ward/malware-check.py read` |

## What you need

- Ymir, and a home (`$YMIR_HOME`).
- Hlidskjalf running (`ymir raise`, then `ymir hlidskjalf`).
- For *Ask every seat*: the fleet registry (`<home>/hodd/data/fleet.json`) and ssh to each seat, the road the session
  scanner uses.

## The security scan

It is never a second scanner. It reads these sources, in this order:

| Source | What it gives | Its road |
|---|---|---|
| `audit` | the doors this machine exposes, measured now | `bin/ward/security-audit.sh check` |
| `verdr` | Vörðr's newest standing report: a check that is not ok, and the report's age | `bin/ward/verdr.sh last` |
| `host-watch` | whether the cyclic look is fresh, and a door file whose hash changed between two looks | `bin/ward/host-watch.sh status` |
| `box-watch` | the machine's pressure, with the culprit's stop command | `bin/ward/box-watch.py read --json` |
| `himinbjorg` | the watchtower's red and amber rows: services, tunnels, the host | `127.0.0.1:3896/doors/*` |

Each source shows its own state:

| State | Means |
|---|---|
| **Live** | measured just now |
| **Cached** | read from a record, with its age |
| **Down** | it should answer and did not; the reason names the road |
| **Not set** | it is not installed or has never run here; the reason says what to do |

A source that is down is never shown as "nothing found".

![The security scan at 1440 px, from fixture data](img/scans-security-1440.png)

![A finding with its mend and look commands at 390 px](img/scans-security-390.png)

## Do it

```bash
bin/ward/security-view.py read            # this seat, as text
bin/ward/security-view.py read --json     # one JSON document, the page's own input
bin/ward/security-view.py read --fleet    # this seat, then every other seat over ssh
```

In Hlidskjalf, open **Scans**. *Measure again now* reads every source again. *Ask every seat* adds the other seats.
A reading is kept for five minutes; the page says how old it is.

The exit code is `1` when any seat has a HIGH or CRITICAL finding, `0` otherwise, and `2` for a wrong argument.

## The repeated-work scan

It finds work done by hand again and again and proposes each piece as a **room** (plan 259 §4.1): an id, a title, a
kind, a prompt, a writer, a schedule and a seat, with its evidence.

| Source | Repeated work it finds | Its road |
|---|---|---|
| `scripts` | a house door (a script under `bin/`) run by hand, outside any errand, in many sessions on many days | `ymir sessions collect` → `<home>/state/sessions/outbox/` |
| `asks` | the same ask typed again in many sessions | `ymir sessions scan` → `<home>/state/sessions/index.db` |
| `errands` | the same errand sent again and again | `<home>/state/eindri-reports/` |

A piece of work is proposed when it was seen in at least 5 sessions on at least 5 days of the last 30
(`LOOP_SCAN_MIN_SESSIONS`, `LOOP_SCAN_MIN_DAYS`, `LOOP_SCAN_DAYS`). The schedule is read from when the work was done:
weekdays, one weekday, or every day, at the hour it was most often done, in the seat's own time zone.

Left out on purpose:

- the house's plumbing, which the contract runs in every session (bearings, replies, the home's door, the finders);
- the gates and the tests, which already run on every push;
- a helper of another repository (only a house door can become a command room);
- anything already a loop: named in `config/cron.yaml`, `config/units.yaml`, or a room or proposal in the home;
- any line of `<home>/config/loop-scan.ignore` (one word or name per line).

**File a proposal.** On the page, *File this room as a proposal* writes `room.yaml`, `prompt.md` and `evidence.md`
under `<home>/bilskirnir/proposals/<id>/`, through `bin/vault/home-sync.sh begin`, then `ship` with the named paths.
The plane has no door to file a room yet; when it has, the same button files it there. A proposal is not a room:
name its writer and its record, then move it to `bilskirnir/rooms/`. Only this seat's own window may file, and only
this seat's proposals.

```bash
bin/records/loop-scan.py read                 # the proposals on this seat
bin/records/loop-scan.py accept <id>          # file one, through home-sync
```

![Repeated work at 1440 px, one proposal filed, from fixture data](img/scans-loops-1440.png)

![Proposed rooms at 390 px](img/scans-loops-390.png)

## The malware check

It looks for miners, stealers and hijackers where they live and start from, and nowhere else. It never deletes,
stops or changes anything, and never runs what it finds. Each finding carries the command to look closer; removing
something is your decision, made after looking.

| Source | What it looks for |
|---|---|
| `processes` | a miner's name or pool address (CRITICAL); a program run from `/tmp`, `/var/tmp` or `/dev/shm`, or from a deleted file (HIGH); a remote-access tool (MEDIUM). An AppImage on its own mount under `/tmp` is one note. |
| `autostart` | `~/.config/autostart`, `/etc/xdg/autostart` |
| `cron` | `crontab -l`, `/etc/crontab`, `/etc/cron.d` |
| `systemd` | the `Exec…` lines of `~/.config/systemd/user` and `/etc/systemd/system` units |
| `shell-rc` | `~/.bashrc`, `~/.profile`, `~/.zshrc`, fish, `/etc/profile.d` |
| `preload` | `/etc/ld.so.preload` holding a library (HIGH) |
| `browser` | an extension forced by policy (HIGH); a Chromium-family extension from outside the store that reads every site with debugger, proxy, native-messaging, cookie or request-blocking rights (MEDIUM); an unsigned Firefox extension (MEDIUM) |

In the files it reads, a line is a finding when it downloads and runs a script, runs encoded text, opens a reverse
shell, names a miner or a pool, forces a library with `LD_PRELOAD`, replaces `sudo`, `su`, `ssh` or `passwd` with
an alias, or runs a program from a temp directory. Commented lines are skipped, and long tokens in a shown line are
masked.

```bash
bin/ward/malware-check.py read            # this seat
bin/ward/malware-check.py read --fleet    # and every other seat
```

![The malware check at 1440 px, from planted fixture data](img/scans-malware-1440.png)

![Findings with their look commands at 390 px](img/scans-malware-390.png)

## Limits

- Mends are shown, never run. Closing a door is your decision. `bin/ward/harden.sh plan` lists the house's mends.
- The audit takes about ten seconds. *Ask every seat* waits for each seat, up to 90 seconds each.
- A seat on an older runtime has no `security-view.py` or `loop-scan.py`. Its row says so.
- The session scanner records which script ran, not its arguments. A command room's proposal asks you to name them.
- The malware check reads Linux places. On another system the places it cannot find say *not set*, never "clean".
  It reads only what this user may read; a root-owned crontab it cannot open is not judged.

## If it does not work

| Symptom | Do this |
|---|---|
| the page says *Down: … gave no reading* | run `bin/ward/security-view.py read` in a terminal and read its error |
| `himinbjorg` is *Not set* | `bin/apps/apps.sh install himinbjorg` |
| `host-watch` is *Not set* | `bin/ward/host-watch.sh run`, then give it a timer |
| `scripts` or `asks` is *Not set* | `ymir sessions collect` or `ymir sessions scan` on that seat |
| *Not filed: home-sync.sh begin refused* | `bin/vault/home-sync.sh status`, then settle the home |
| a seat row says ssh could not reach it | `ssh <seat>` by hand; check its row in the fleet registry |

## CHANGE LOG

- **2026-12-12** — written with the security scan (plan 259 §15.8, track D, errand `bilskirnir-scans`).
- **2026-12-12** — the repeated-work scan added: its sources, what it leaves out, filing a proposal.
- **2026-12-12** — the malware check added: its sources, what a suspect line is, what it never does.
