# Seat: ssh sessions and forced commands enter the build-nice ceiling (P-0185)

**2026-12-15 — plan 448 / plan 419 / P-0185.** Work run on a dev seat over ssh from another fleet machine (a vitest
run in a plain sshd session) stood outside the governor and build-nice, at full priority, and drove the load past what
the cores could carry.

### What changed

- `bin/seat/ssh-scope.sh`:
  - `install [--rc FILE]` seats one idempotent block in the user's `~/.ssh/rc` (mode 600, operator lines kept, no sudo);
  - `session` runs from `~/.ssh/rc` before sshd starts the shell or the remote command; on a seat that declares it
    (`$YMIR_HOME/config/machines/<host>/ssh-ceiling`, or `YMIR_SSH_CEILING=1`) it adopts the sshd session (its parent)
    with `agent-scope.sh adopt --ceiling`, so interactive and non-interactive ssh work inherit the cgroup and nice;
  - `exec -- <command...>` runs a forced command or wrapper through `agent-scope.sh --ceiling`.
  It writes nothing to stdout (scp/git-over-ssh read that stream) and never fails a login.
- `bin/seat/tests/test_ssh_scope.sh` (gate `9358-ssh-scope.sh`) proves install idempotency/mode, that an undeclared
  seat runs no adopt, that a declared seat adopts the parent with `--ceiling`, and that `exec` wraps the command.
- Activation on a seat: `bin/seat/ssh-scope.sh install`, then add
  `$YMIR_HOME/config/machines/<host>/ssh-ceiling` (deliberately not added to the shared home from this branch).

### Test

`bash bin/seat/tests/test_ssh_scope.sh` — 7 cases pass.

### Files

`bin/seat/ssh-scope.sh`, `bin/seat/tests/test_ssh_scope.sh`, `bin/gates/checks.d/9358-ssh-scope.sh`
