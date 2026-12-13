# time · unversioned · 2026-12-13 — writing the update job's brief runs no command

## What happened

`bin/time/nornir-job-groa-update.sh` writes its brief with an unquoted heredoc (`<<EOF`), so the machine's facts can
be filled in. Four lines of that brief named commands in Markdown backticks without escaping them. Inside an unquoted
heredoc a bare backtick is a command substitution, so every run of the job, `--dry` included, executed
`bin/desktop/desktop-verify.sh`, `bin/gates/guards/desktop-main-guard.sh`, `bin/desktop/main-tree.sh` and
**`bin/host/omarchy-install.sh`**, and pasted their output into the brief. The two `· desktop …` spans printed
`line 76: ·: command not found`. Found by the fleet loop on 2026-12-13, running `--dry` on the heart before scheduling
the job: the brief held desktop-verify's table and the Omarchy installer's output. On an Omarchy host, the installer
would have run unasked on every update.

## What changed

- The four lines escape their backticks, so the brief names the commands as text for the agent to run after Gróa.

## Proof

`bin/time/tests/test_groa_brief_runs_nothing.sh`. Statically, no unquoted heredoc in the job substitutes a command
other than the generated date. Live, a `--dry` run writes the installer's name as text and runs nothing as a command.
It fails on main (all three checks) and passes here.
