# A shadow room's walls are checked before it is given work

**What was wrong.** Where the kernel refuses unprivileged user namespaces and the AppArmor profile is not seated,
bwrap cannot wall a shadow room. The daily briefing said `shadow_unwalled` and the canary and digest "crashed"
(P-0102, P-0099, P-0100); nothing told the operator why or what to do (plan 446, item 3).

**What changed.**

- `bin/apps/apps.py` gained `walls` (`bin/apps/apps.sh walls`): it runs bwrap with `--unshare-user` in a throwaway
  profile, the way a room will be walled, and files the verdict at `$XDG_STATE_HOME/ymir/room-walls.json`:
  `walled`, or `unwalled` with the first refusal (`AppArmor`, `userns`, `runtime download`), `needs_you: true` and,
  for AppArmor, the one-time sudo command. It exits 1 when unwalled.
- A room reads that file before it is given work; an unwalled room says so on the Needs-you page and is not run in
  shadow. Gimlé is its own app outside this repository, so its owner reads `room-walls.json`.
- Eir's `apps` surface runs `apps.sh walls` every night beside `preflight --all`.
- Test: `bin/apps/tests/test_apps_preflight.sh`, section 8 (refused bwrap, absent profile, missing bwrap, walled).

**Proof.** `bash bin/apps/tests/test_apps_preflight.sh` · `python3 bin/apps/tests/test_apps.py`.
