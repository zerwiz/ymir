# Scans — what the house already measures, on one page per seat

## What it is

**Scans** is a page in Hlidskjalf (the rail's *Scans* gate). Each scan is a view. It reads what the house already
measures and puts it on one page per seat. Every finding carries its severity, the file or port it is about, the
remedy in words, the command that mends it, and the command that looks closer. The page never runs a mend. You copy
the command and run it yourself.

| Scan | Reads | Command |
|---|---|---|
| **Security** | the ward: the audit, Vörðr's report, the host watch, the box watch, the watchtower | `bin/ward/security-view.py read` |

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

## Limits

- Mends are shown, never run. Closing a door is your decision. `bin/ward/harden.sh plan` lists the house's mends.
- The audit takes about ten seconds. *Ask every seat* waits for each seat, up to 90 seconds each.
- A seat on an older runtime has no `security-view.py`. Its row says so.

## If it does not work

| Symptom | Do this |
|---|---|
| the page says *Down: … gave no reading* | run `bin/ward/security-view.py read` in a terminal and read its error |
| `himinbjorg` is *Not set* | `bin/apps/apps.sh install himinbjorg` |
| `host-watch` is *Not set* | `bin/ward/host-watch.sh run`, then give it a timer |
| a seat row says ssh could not reach it | `ssh <seat>` by hand; check its row in the fleet registry |

## CHANGE LOG

- **2026-12-12** — written with the security scan (plan 259 §15.8, track D, errand `bilskirnir-scans`).
