# The freshness ward

The house could say what state a thing was in: disk, load, pin, doors. It could not say when a repeating duty last
ran, or whether that was inside its interval. A duty that stopped (a mend with no timer, contracts unrun for nine days,
a registry never probed again) showed up nowhere. The freshness ward reads one register of duties and says, for each
one, whether it ran on time.

## The register

The register is the home's `hodd/config/duties.yaml`. It is private, because it names the operator's own schedule.
Each duty has five fields:

| Field | Meaning |
|---|---|
| `door` | the command that does the duty, repo-relative |
| `interval` | how often it must run: `90s`, `15m`, `1h`, `1d`, `7d`, or `unknown` |
| `stamp` | what proves it last ran: `cron` (the clock's log), `file:<path>`, `json:<path>#<key>`, `unit:<timer>` |
| `mend` | `safe` (the clock runs it unattended), `ask` (the operator's word) or `never` (report only) |
| `roles` | the fleet roles that own it; another machine reads SKIP. Leave it out for every role |

A path that starts with `state/` is under the state shelf, and `{host}` in a path is this machine's short name.

## Commands

```
bin/ward/freshness.sh check            # one row per duty; exit 1 when a duty is STALE or NEVER
bin/ward/freshness.sh check --json     # the same, for a hall or the trouble panel
bin/ward/freshness.sh --derive         # the register as the doors stand today (cron rows and user timers)
bin/ward/freshness.sh cron             # the Nornir rows the safe duties need
bin/ward/freshness.sh cron --apply     # write them into one marked block of the home's config/cron.yaml
```

## The states

| State | Meaning |
|---|---|
| `fresh` | the stamp is inside the interval (with a small grace, a tenth of the interval, at least 2 minutes) |
| `STALE` | the stamp is older than the interval. The line names the age, the interval and the door |
| `NEVER` | the duty has a stamp declared, and nothing is there (a timer that never fired is NEVER) |
| `UNKNOWN` | the interval or the stamp is not declared. This is a question for the duty's owner, never a guess |
| `SKIP` | the duty is another role's, or its timer is not installed on this machine. A timer that is installed but switched off is not SKIP: its last trigger is judged against the interval (STALE or NEVER), and the line names `systemctl --user enable --now <timer>` |

## How it fits

- **The clock owns the safe duties.** `cron --apply` gives every `safe` duty a row. A duty already on the schedule
  is kept as it is, so nothing runs twice. A safe duty with no row is named at once, and it reads STALE within one
  interval.
- **The trouble panel carries it** as the `duties` row, so the fleet read names a stale duty without a new door.
  The panel's notice is said once per turn to red.
- **It mends nothing.** It names the door, and the door's own safe path does the work.

## CHANGE LOG

- **2026-12-14** — first page, with the ward (plan 426, errand plan426-freshness).
- **2026-12-14** — the SKIP row: a timer installed but switched off is judged STALE or NEVER, never SKIP (judge item on PR #1184, errand rework-1184-62d7947).
