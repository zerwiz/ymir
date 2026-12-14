## agents · unversioned · 2026-12-14 — a worker can be seated over ssh

### Why
An ssh or cron shell is not a login shell, so `~/.local/bin` is not in its PATH. `eindri-start.sh` did not find
herdr there, said herdr was not installed, tried tmux and failed, so a helm could not dispatch to another machine
(P-0092). The script now adds `~/.local/bin` to the end of PATH when it is missing.

### Files
- `bin/agents/eindri-start.sh`
- `bin/agents/tests/test_start_over_ssh.sh`
