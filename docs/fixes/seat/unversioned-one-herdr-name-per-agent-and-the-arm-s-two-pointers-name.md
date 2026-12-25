## seat · unversioned · 2026-12-25 — one herdr name per agent, and the arm's two pointers name one live pane

### Why
Plan 460. Herdr showed `reviewer`, `nornir-update`, `None` and terminal titles such as `π - <release sha>`,
which change with every release directory. Six panes in the `arm` workspace each looked like an arm.
`.arm.pane` still named a pane gone since a restore, while `.pi-helm-pane` named the live arm, so the doors
that read `.arm.pane` (msg-origin, rodd-room, the wake drain) aimed at a ghost.

### What changed
- **One grammar, one home:** `bin/seat/herdr-names.sh` makes, parses and applies `arm:<seat>`,
  `eindri:<errand>`, `review:<target>`, `nornir:<job>` and `shell`. `set` names the pane label and the herdr
  agent together.
- **The arm:** `bin/seat/arm-seat.sh` writes `.pi-helm-pane` and `.arm.pane` together, atomically, and names
  the pane `arm:<primary>`. It registers the name again on every `ensure` pass and on every watch check,
  so a restore that drops the name is mended within 30 seconds. It names nothing while another live
  session holds the lock: naming a pane the helm's invites its pi to take a free lock. `status` prints an
  `arm_name` line with the wanted name, the herdr name, both pointers, and whether they agree.
- **Eindri:** `bin/seat/herdr-run.sh` labels the tab, renames the pane and the agent, starts and prompts
  the agent as `eindri:<errand>`. The errand id itself is unchanged everywhere else (files, env, meta,
  watch). `bin/agents/eindri-start.sh` seats through herdr-run and so gets the same name.
- **pi seats:** `bin/pi/pi-seat.sh` uses `eindri:<name>`, not `pi:<name>`, for the tab, the pane and the
  agent. `PI_SEAT_NO_WATCH=1` skips arming the watch (for tests).
- **The reviewer:** `bin/forge/review-seat.sh` starts `review:<repo>`, not `reviewer`. Its legacy-shape
  adopt still accepts the old name.
- **Nornir:** `bin/time/nornir-job-groa-update.sh` names its pane `nornir:groa-update` and closes its last
  run's tab before it opens the next, unless pi still runs in it.
- **Readers:** `bin/seat/who.sh`, `bin/seat/roster.sh`, `bin/agents/eindri-watch.sh` and
  `bin/agents/eindri-seen.sh` find an errand by its bare id when herdr holds `eindri:<id>`.

### Proof
- `bin/seat/tests/test_herdr_names.sh` (new): the grammar, parsing, `set`, `arm-seat`, both readers, and
  wards on every launcher.
- `bin/pi/tests/test_pi_seat_names.sh` (new): a pi seat's tab, pane and agent are all `eindri:<name>`.
- `bin/seat/tests/test_arm_autoboot.sh`: both pointers name the live pane, the pane and agent are
  `arm:forseti`, a second pass renames nothing, and a stale `.arm.pane` and a lost name are mended. The
  reuse ward still holds: nothing is named beside a foreign lock holder.
- `bin/agents/tests/test_sender_direct.sh`: its herdr stub now files a prompt aimed at `eindri:<id>` under
  `<id>`.

### Files
- `bin/seat/herdr-names.sh`
- `bin/seat/arm-seat.sh`
- `bin/seat/herdr-run.sh`
- `bin/pi/pi-seat.sh`
- `bin/forge/review-seat.sh`
- `bin/time/nornir-job-groa-update.sh`
- `bin/seat/roster.sh`
- `bin/seat/who.sh`
- `bin/agents/eindri-watch.sh`
- `bin/agents/eindri-seen.sh`
- `docs/features/herdr-pane-names.md`
