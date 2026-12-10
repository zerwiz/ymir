# A notification that is clicked opens something

**Date:** 2026-12-10 · **Component:** notify (`bin/notify/open-target.sh`, `bin/notify/send.sh`)

## What was wrong

The operator clicked the house's notifications and nothing happened. Four faults, measured on a GNOME seat:

1. **The click never came back.** Ubuntu confines `/usr/bin/notify-send` with an AppArmor profile that lets it
   send `GetServerInformation` and `Notify`, and nothing else. `--action` asks for `GetCapabilities`, is denied,
   prints `Actions are not supported by this notifications server`, and shows a toast with no action. The error
   went to `/dev/null`, so the door reported `click: yes`.
2. **Tests reached the real desktop.** The notify proofs ran the hotline's desktop leg with the seat's own
   notifier, so their fixture lines arrived as real toasts from a worker's worktree.
3. **The targets were dead.** With the local gate down, a `yl:` route opened nothing, and a toast with no target
   had nowhere to go.
4. **The waiter died or misfired.** It was a child of its caller, so a scheduled job's cgroup took it along. Where
   it did live, it ran the click on any exit of `notify-send`, so closing a toast could open its target.

## What changed

- The click travels over the session bus: the waiter sends the toast and listens for `ActionInvoked` itself
  (python `gi`). `notify-send --action` stays as the road for a seat that does not confine it. With no road, the
  title says `(no link)`.
- The waiter runs in its own systemd scope (else its own session), and the caller returns only after the waiter is
  out. Only the `default` action opens anything.
- A toast is refused when the code runs from a git worktree, under a throwaway home, or beneath a test script;
  `send.sh` refuses the real Bot API in the same cases. `YMIR_NOTIFY_ALLOW_TOAST=1` allows it. Each test that
  reaches the hotline also shims the notifiers.
- A new `gimle:<route>` kind opens a page on the online front. Its base is `YMIR_GIMLE_URL`, else
  `<home>/config/gimle.env` (`config/gimle.env.example`). A toast with no target opens its front; `yl:` falls back
  to it when the local gate is down. Without a base, both say `(no link)`.
- A terminal editor in `$EDITOR` is skipped (a click has no terminal), so the file goes to `xdg-open`.
  `--check` names a missing editor, and says whether Gimlé is configured and which road carries a click.
- `bin/desktop/display-lib.sh` called `notify-send` itself; it now goes through the door.
- `--check` reports whether AppArmor confines `notify-send`.
- The hotline shows a toast only for what needs the operator (HIGH and up: `Needs you:`, `--ask`:
  `Needs your answer:`) or what finished for them (`--done`: `Done:`). A plain MEDIUM line still reaches the arm
  and the record, but no longer the desktop. The assistant's day report is sent with `--done`.
- The title ends with what the click opens (`— opens plan 230`).
- A click only opens. `--exec` is honoured for the question dialog (`bin/notify/approve.sh <id>`) and for no other
  command.

## Proof

- `python3 bin/notify/tests/test_toast_never_leaks.py` — no toast and no Bot API post from a test; the click comes
  back over a private bus; closing opens nothing; the waiter outlives a killed cgroup.
- `bash bin/notify/tests/test_open_target.sh` — `gimle:`, the fallback, `(no link)`, `--check`, the titles, the
  refused commands.
- `python3 bin/notify/tests/test_alert_owner_road.py` — which lines reach the desktop, and under what title.
- By hand: a GNOME Shell run headless on a private bus; a pointer click on its banner opened the target.

## What is not closed

- A seat without `config/gimle.env` has no Gimlé default: its target-less toasts still say `(no link)`.
- `systems/skirnir/services/learn.sh` and `telegram.py` pass `--exec` to `send.sh`, which has no such flag, so
  those two questions are refused before they are sent. This predates the change. Their scripts approve with no
  question asked, so mending it means asking through the dialog first.
- The guard reads `/proc` to find a calling test. On a seat without it, the worktree and throwaway-home checks
  still hold.
