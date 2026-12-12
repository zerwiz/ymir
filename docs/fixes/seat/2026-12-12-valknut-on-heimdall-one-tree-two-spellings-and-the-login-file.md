## seat · 2026-12-12 — `valknut-load --check` on heimdall: one tree spelled two ways, and the login file bash reads

### Why

`bin/seat/valknut-load.sh --check` failed on heimdall with three rows:

1. `worktree of the seat's repository — FAIL — it carries its OWN ~/ymir-runtime/.pi/extensions`
2. `two load paths, so no seat — FAIL`
3. `pi first on PATH is the door — FAIL — ~/.local/share/mise/shims/pi shadows it`

Rows 1 and 2 had a single cause. The seat root in `~/.pi/agent/extensions/.ymir-root` is the release's real path, and the
check runs from `~/ymir-runtime`, the symlink to it. The resolver compared the two strings, found them different, and
asked git. Heimdall's releases carry their own `.git`, so both spellings named one repository, and the pin was judged a
worktree of itself that carries a second extension home.

Row 3: on heimdall, `~/.bash_profile` exists and sources only `~/.bashrc`, which returns at once when the shell is not
interactive. `bash -l` reads the first of `~/.bash_profile`, `~/.bash_login` and `~/.profile`, and never the rest. The
pi door's block sat in `~/.profile`, so a login shell that is not a prompt (a unit, a cron row, an ssh command) got
mise's shim first.

### What changed

- `bin/seat/valknut-load.sh`: the seat root and the tree are compared by physical path (`pwd -P`) before git is asked.
- `bin/seat/harness-extensions-install.sh`: for bash, the block is written to the login file bash actually reads
  (`~/.bash_profile`, else `~/.bash_login`, else `~/.profile`) and to `~/.bashrc`. A seat that already has the block in
  `~/.profile` gains it in `~/.bash_profile` on the next install or update, marker to marker, with no operator line touched.

### Proof

- `bin/seat/tests/test_valknut_worktree_seal.sh`: two new rows (the seat through a symlink is its own home, and `--check`
  does not blame it). Both fail on the old resolver.
- `bin/seat/tests/test_pi_door_path.sh`: 13 passed. The two new rows (the block lands in `~/.bash_profile`, and
  `bash -lc 'command -v pi'` names the door behind an Omarchy-style `.bashrc`) fail on the old installer.
