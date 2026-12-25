# Herdr pane names — one name per agent, and one arm

## What it is

Every pane Ymir opens in herdr carries one stable name. The same name is used as the pane's label in
the sidebar and as the agent's name in `herdr agent list`. You can see what each pane is without
reading its terminal title, which changes with every release directory.

| What stands in the pane | Its name | Example |
|---|---|---|
| the arm holder (the helm) | `arm:<seat>` | `arm:forseti` |
| an Eindri worker | `eindri:<errand>` | `eindri:audit-459-fixes` |
| a reviewer or judge seat | `review:<target>` | `review:ymir` |
| a Nornir job | `nornir:<job>` | `nornir:groa-update` |
| a plain shell | `shell` | `shell` |

Workspace labels do not change (`arm` stays `arm`). A finished pane keeps its name. Herdr's own
status column says `done`.

There is one arm. Its pane is named `arm:<seat>`, and both pointers in the home's state name that same
live pane: `.arm.pane` and `.pi-helm-pane`.

## What you need

- herdr. Both `pane rename` and `agent rename` are used. A herdr that lacks one verb still gets the
  other.
- A named seat (`primary=` in `~/.pi/agent/extensions/.ymir-seat`). An unnamed seat's arm stays
  `arm:unnamed`; no name is invented (RULES/44).

## Do it

```bash
herdr agent list                                   # one stable name per live agent
bin/seat/arm-seat.sh status                        # the arm's name and both pointers, and whether they agree
bin/seat/herdr-names.sh make eindri my-errand      # the name a worker gets: eindri:my-errand
bin/seat/herdr-names.sh id eindri:my-errand        # the errand inside a name: my-errand
bin/seat/herdr-names.sh set <pane> <name>          # name a pane by hand (label and agent)
```

`arm-seat.sh status` prints a second line:

```
arm_name[1]{want,herdr_name,helm_pane,arm_pane,agree}:
  "arm:forseti","arm:forseti","w1:p1","w1:p1","yes"
```

## How it keeps itself right

- **At creation.** The launchers name their pane when they open it: `bin/seat/herdr-run.sh` and
  `bin/agents/eindri-start.sh` (through herdr-run), `bin/pi/pi-seat.sh`, `bin/forge/review-seat.sh`,
  `bin/time/nornir-job-groa-update.sh` and `bin/seat/arm-seat.sh`.
- **After a restore.** A herdr or pi restore gives a pane back with no name. `arm-seat.sh` registers
  the arm's name again on every pass and on every watch check (every 30 seconds), and mends
  `.arm.pane` when it points elsewhere. It does this only while the arm's pi holds the lock. Naming a
  pane the helm's lets its pi take a free lock, so a pane beside another live holder is never named.
- **One pane per Nornir job.** The groa-update job closes its last run's tab before it opens the next,
  unless pi still runs in it. Old auto-update shells no longer pile up in the arm's workspace.
- **Readers accept both forms.** An errand id still finds its pane whether herdr holds `my-errand`
  or `eindri:my-errand`: `bin/seat/who.sh`, `bin/seat/roster.sh`, `bin/agents/eindri-watch.sh` and
  `bin/agents/eindri-seen.sh`.

## If it goes wrong

- **The arm's pane shows a terminal title, not `arm:<seat>`.** Run `bin/seat/arm-seat.sh ensure`.
  It names the pane when the arm's pi holds the lock. If it does not, read the `lock_owner` field of
  `arm-seat.sh status`.
- **`agree` is `no`.** One pointer names a pane that is gone. `arm-seat.sh ensure` (or the running
  `ymir-arm` unit, within 30 seconds) mends it.
- **A worker shows its bare errand id.** It was seated before this change. New seats are named
  `eindri:<errand>`. Name an old one by hand with `herdr-names.sh set`.

The grammar lives in one file, `bin/seat/herdr-names.sh`. Its test is
`bin/seat/tests/test_herdr_names.sh`. The arm's pointers are proved in
`bin/seat/tests/test_arm_autoboot.sh`, and a pi seat's names in `bin/pi/tests/test_pi_seat_names.sh`.

## CHANGE LOG

- **2026-12-25** — the page was written for the change that made it true (plan 460).
- **2026-12-25** — forseti (helm): review fix: an unnamed seat's arm stays `arm:unnamed`; no host name is invented (RULES/44). Source: judge review of PR #1318.
