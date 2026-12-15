# The home lives on the heart

## What it is

Your private home has one writer: the heart, your always-on machine. Every other machine sends its changes there and
keeps a copy for the day the heart is down. Two machines can no longer drift apart or take the same plan number.

## What you need

- A fleet with a heart named in `hodd/data/fleet.json`, reachable on your tailnet.
- A door token for each seat: `bin/ward/door-token.sh issue <seat>` (once).
- `git` and `python3` on every machine.

## Turn it on

Do these in order.

1. On the heart, update Ymir, then raise its services and publish the new door:

   ```bash
   bin/fleet/fleet-ensure.sh ensure
   systemctl --user restart door-ward
   bin/fleet/fleet-ensure.sh doors --fix
   ```

   You see `home-door` among the owed services, and port 8324 as `served`.

2. On the heart, commit its own uncommitted files. Run it once without `--apply` first to read the list:

   ```bash
   YMIR_HOME_DOOR=1 bin/vault/home-door.sh migrate
   YMIR_HOME_DOOR=1 bin/vault/home-door.sh migrate --apply
   ```

3. On the heart, add `"home_door": true` to `hodd/data/fleet.json` and ship it:

   ```bash
   bin/vault/home-sync.sh ship "fleet: the home door is on" hodd/data/fleet.json
   ```

4. On each seat, update Ymir, then send its files once. The same run brings the switch over:

   ```bash
   YMIR_HOME_DOOR=1 bin/vault/home-door.sh migrate
   YMIR_HOME_DOOR=1 bin/vault/home-door.sh migrate --apply
   bin/vault/home-door.sh mode
   ```

   You see two lists (to send, and held with the reason), then `seat`.

5. On each seat, start the 5 minute backup timer and prove the road:

   ```bash
   bin/vault/home-sync-clock.sh --install-timer
   bin/vault/home-door.sh check
   ```

   You see `a write lands on the heart and the backup is fresh`.

## Use it

Nothing new to learn. Edit as before:

```bash
bin/vault/home-sync.sh begin
bin/vault/home-sync.sh ship "what I changed" path/to/file.md
```

See what is waiting:

```bash
bin/vault/home-sync.sh status
```

## Notes and limits

- **Logs never conflict.** The runes, the message logs, the well log and the daily log are only ever added to. They
  travel by themselves every 5 minutes.
- **The off-site push never holds the door.** The home's writer lock is taken for local work only — a merge, a
  commit — and dropped before any fetch or push, so a GitHub that is slow or absent costs a seat's write nothing.
- **Heart down:** you read your backup. Your writes wait in `state/home-queue` (visible in the home's state shelf) and are sent in order later. Your write's answer says `QUEUED, not saved`. You cannot take a new plan number until the heart answers.
- **A stale write re-bases itself.** When someone else changed the file first and the two edits do not overlap, the door merges your copy onto the heart's and ships it without a hand. A real conflict is still refused and waits for `take`.
- **The home refuses a hand-made commit.** A pre-commit/commit-msg guard installed by `home-sync.sh setup` refuses a direct `git commit` in `$YMIR_HOME` and names the owner of each path in `bin/vault/home-writers.yaml`; write through `home-sync.sh ship` or the home door instead.
- **A file you have changed and not shipped is never overwritten** by the backup refresh.
- **A refresh that is cut short finishes itself.** The backup writes the heart's files first and moves its HEAD last,
  and it records the move it is making before it starts, so a timeout, a killed probe or a crash is picked up by the
  next refresh instead of leaving an old copy of a file where the heart has newer text.
- One write is limited to about 12 MB.
- The canary shows a "Needs you" row when writes are waiting, when one was refused, or when the backup is stale.

## If it does not work

| You see | Do this |
|---|---|
| `REFUSED — stale base` | If the edits do not overlap the door re-bases and ships them itself. When it still refuses, someone changed the same lines: run `bin/vault/home-door.sh take <file>`. Your version is set aside, the heart's takes its place. Make your change again and ship. The refusal clears when that file ships again, so the canary's "Needs you" row goes on its own. |
| `QUEUED — the heart does not answer` | Nothing is lost. Check the heart is on. The writes go when it answers. |
| `the bearer token is not one this door knows` | Issue this seat a token: `bin/ward/door-token.sh issue <seat>`. |
| You want the old behaviour back | Set `"home_door": false` in `hodd/data/fleet.json` on each machine. |

## CHANGE LOG

- **2026-12-11** — an Eindri (errand heart-home-door): written with the feature (plan 126).
- **2026-12-11** — an Eindri (errand rework-1042-f1cba4d): the stale-base row now says the refusal clears when the
  file ships again, and *Notes and limits* says the off-site push never holds the door's writer lock. Why: the judge's
  two items on pull request #1042 (both faults found in use, not in reading).
- **2026-12-11** — an Eindri (errand rework-1042-ba71226): *Notes and limits* now says a refresh that is cut short
  finishes itself. Why: the judge on pull request #1042 found the refresh could leave the heart's newer files behind
  as stale copies, which the next ship sent back over the heart's own text (source: the judge's item on PR #1042).
- **2026-12-15** — Eindri fix-plan-442: a stale write now re-bases itself by a clean three-way merge, the queue is
  visible at `state/home-queue`, and the home refuses a commit written outside its door. Source: plan 442
  (P-0094, P-0020, P-0013, P-0154).
