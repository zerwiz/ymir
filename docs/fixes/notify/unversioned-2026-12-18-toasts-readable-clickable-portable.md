## notify · unversioned · 2026-12-18 — toasts are readable, open the page that shows the problem, and reach the desktop senders on each platform

### Why
A toast on Omarchy showed only "-a" over "Ymir". `open-target.sh` called `omarchy-notification-send` with `-a <app>`,
a flag that sender does not have (its flag is `--app-name`). The sender took `-a` as the headline and "Ymir" as the
description, so the real title and body were lost on every toast sent that way.

Beyond the bug, a toast is for a person. Titles could carry machine tags (`[host · tool/CRITICAL]`, `pid 123`, hex ids),
and a problem toast with no target opened the generic fleet page instead of the page that shows the problem.
The only desktop senders were Omarchy's and `notify-send`, so a Mac or a Windows seat showed nothing.

### What changed
- `open-target.sh`: `-a` became `--app-name`; the toast carries the Ymir icon file as its picture (`-i <icon>`),
  overridable with `YMIR_NOTIFY_ICON` (documented in the door's Env list).
- `plain_title`: every toast title loses a leading dash, bracketed machine tags, pids and long hex ids; a title that is
  only noise becomes "<app> has something for you to look at". POSIX ERE only, so it runs the same on macOS and Git Bash.
- `native_toast`: when neither Omarchy's sender nor `notify-send` exists, macOS uses `terminal-notifier` (with the
  picture) or `osascript`, and Windows or WSL use PowerShell. The text travels in the environment, never inside the
  script, so a quote cannot become a command. Debian and Ubuntu keep using `notify-send` (libnotify-bin), unchanged.
  macOS and Windows are proved with stand-in senders only: the fleet has no real Mac or Windows desktop.
- `send.sh`: a line with no `--target` opens the Hlidskjalf page that shows its problem: wards, engine, tests and
  failures open Decisions; review and judge open Reviews; seat and runtime open Runtime; errands open Fleet; any other
  HIGH or CRITICAL line opens Decisions.

### Proof
`bash bin/notify/tests/test_toast_plain_and_portable.sh` (35 proofs, including a behavioural `send.sh` routing proof:
every problem source, an unknown source at HIGH and MEDIUM, a hall-page source and an explicit `--target` each run
`send.sh` in a throwaway home and read the resolved target from its Runes record). `test_open_target.sh` and
`test_notify_opens_its_app.sh` still pass. `python3 bin/notify/tests/test_toast_never_leaks.py` passes 10 tests.
`bash bin/gates/tests/test_every_test_runs.sh` reports 0 unlisted tests; the proof runs in the gate
`toast-plain-and-portable` (`bin/gates/checks.d/9386-toast-plain-and-portable.sh`). `bash bin/gates/guards.sh
--base origin/main` is clean on the changed paths.

### Files
- `bin/notify/open-target.sh`
- `bin/notify/send.sh`
- `bin/notify/tests/test_toast_plain_and_portable.sh`
- `bin/gates/checks.d/9386-toast-plain-and-portable.sh`
- `docs/features/every-message-opens.md`
- `docs/features/_catalogue/entries/03-051-every-message-opens.md`
