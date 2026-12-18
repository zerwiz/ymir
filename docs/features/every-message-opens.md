# Every message opens — a toast that goes somewhere

> A notification that looks clickable and does nothing is worse than one that plainly cannot be
> clicked: it teaches you to stop trying. So every message the house shows carries a **target**,
> and one door — `bin/notify/open-target.sh` — both shows the toast and opens the target.

## What it is

One door with two jobs. It **sends** the desktop toast, and it **opens** what the toast points at
when you click. Every subsystem that used to call a notifier itself now goes through it, so the
manner cannot drift and a dead link cannot hide.

A target is one of five kinds:

- a **file** — `file:<path>`, absolute or home-relative (`hodd/…` resolves inside your home);
- a **plan** — `plan:230`, resolved to that number's file in the plan ledger;
- a **pull request** — `pr:https://…`, opened in your own browser;
- a **Hlidskjalf route** — `yl:fleet`, opened at `http://127.0.0.1:3888/#/fleet`, or the same route on
  Gimlé when that local gate is down;
- a **Gimlé page** — `gimle:<route>`, on your fleet's online front.

**Every notification opens the app it came from.** A message with no target of its own opens its app:
an app that has a hall page (Snotra → `yl:snotra`, and a hotline line whose `--source` names one) opens
that page, Gimlé opens Gimlé, and any other app opens Gimlé's front, or the local seat (`yl:fleet`) when
no Gimlé is set. `open-target.sh app-target <app>` says which.

**A line with no target opens the page that shows its problem.** `send.sh` maps a problem line's source
to the Hlidskjalf page where the answer lives: wards, the engine, tests and failures open **Decisions**;
a review or a judge verdict opens **Reviews**; a seat, helm or runtime line opens **Runtime**; an errand,
Eindri or council line opens **Fleet**; any other HIGH or CRITICAL line opens **Decisions**. A source that
is itself a hall page (Snotra, mail, cron …) keeps its own page instead (`yl:<source>`), and an explicit
`--target` always wins.

**A toast shows its title and its picture.** The app name travels to the desktop sender as its app-name,
the title is cleaned to plain words (a leading dash, a `[host · tool/SEVERITY]` tag, a `pid` number and a
long hex id are dropped), and the Ymir icon is sent as the picture instead of the bullet glyph. A title
that is nothing but that noise becomes "<app> has something for you to look at".

## What you need

For the toast:

- Omarchy's own `omarchy-notification-send`;
- `notify-send` on Debian, Ubuntu and the other freedesktop seats;
- `osascript` on macOS, with `terminal-notifier` for the picture; and
- PowerShell (`powershell.exe` or `pwsh`) on Windows and WSL.

The text and the picture reach those senders through the environment, never inside the script text, so a
quote in a title can never become a command. The macOS and Windows roads are proved with stand-in programs
only: the fleet has no real Mac or Windows desktop. Set `YMIR_NOTIFY_ICON` to show another picture; the
default is `apps/hlidskjalf/public/ymir-icon.png`.

`xdg-open` (or `open` on macOS) is needed to open a target. If no notifier exists the message is still
recorded — a silent host is not a lost message.

On GNOME the click comes back over the session bus, which needs python's `gi` (`python3-gi`). Ubuntu
does not let `notify-send` hear a click.

For Gimlé, copy `config/gimle.env.example` to `<your home>/config/gimle.env`, uncomment the line and set
your real address. The template's address is a placeholder: the door refuses any `example.org`,
`example.com` or `example.net` host and names the file, so a copy left unedited gives the seat no Gimlé
(toasts open the local seat) rather than a link to nowhere.

## The commands

```sh
bin/notify/open-target.sh --check                      # what this seat can open and show with
bin/notify/open-target.sh resolve plan 230              # does it exist? prints the file, changes nothing
bin/notify/open-target.sh file hodd/docs/INDEX.md       # open it now
bin/notify/open-target.sh toast --title "Meeting digest" --body "3 rows" --target file:<digest.md>
bin/notify/send.sh --source snotra --severity MEDIUM --message "the digest is ready" \
    --target file:<digest.md>                          # the hotline carries the target too
```

## Limits — what it will not do

- **A message that can open nothing is refused at send time.** The toast is not shown (exit 4) and the
  reason is named; its dry run says `(no link)`. A seat whose notifier cannot carry a click back still shows
  a good target's toast, titled `(no link)`.
- **A placeholder is never an address.** A target on an `example.org`/`.com`/`.net` host is refused by
  `open-target.sh vet`, and `send.sh --target` refuses it before anything is written (exit 2).
- **A test or a git worktree cannot reach you.** Its toast and its Telegram post are refused.
  `YMIR_NOTIFY_ALLOW_TOAST=1` allows one on purpose.
- **A target that has gone is refused** (`(target missing)` in its dry run), opens nothing, and files one
  finding with the hotline so the dead link gets fixed instead of clicked again.
- **A route is not a promise.** If the local gate is down and no Gimlé is configured, the door says
  so (exit 4) and opens nothing.
- A file opens in your editor when `$VISUAL`/`$EDITOR` names a windowed one, otherwise in the desktop's
  default handler.
- Closing a notification opens nothing.
- **A toast title is cleaned before it shows.** A leading dash, a machine tag (`[host · tool/SEVERITY]`), a
  `pid` number and long hex ids are dropped; a title that is only noise becomes "<app> has something for you
  to look at".
- **A click only opens.** It never runs a job or approves anything by itself; a question opens a dialog
  and waits for your answer.
- **A toast says what it is when it is one of those.** A line that needs you says `Needs you:`, a question says
  `Needs your answer:`, and a line that finished something says `Done:` — and the title ends with what the click
  opens. A plain MEDIUM line still toasts (never in the small hours) with its own words, and everything else stays
  in the record and wakes the arm.

## If it does not work

`open-target.sh --check` names each piece and whether it answers: the opener, the editor, the gate,
Gimlé, the notifier and the road a click comes back by. If the click does nothing, run `open-target.sh resolve <kind> <value>` — it is the
same resolver the click uses, and it says what it found.

## Files

`bin/notify/open-target.sh` · `bin/notify/send.sh` · `bin/notify/tests/test_open_target.sh` ·
`bin/notify/tests/test_notify_opens_its_app.sh` · `bin/notify/tests/test_toast_plain_and_portable.sh` ·
`.agents/config/gimle.env.example`

## CHANGE LOG

- **2026-11-09** — written with the door it describes (plan 230 N1/N2, plan 231 R4):
  the four target kinds, the three-way title rule, `send.sh --target`, and the four
  senders repointed at it.
- **2026-12-10** — the `gimle:` kind and its default, the `yl:` fallback, the click over the session bus,
  the refusal of tests and worktrees, plain titles, a click
  that only opens (fix note `docs/fixes/notify/2026-12-10-every-click-opens.md`).
- **2026-12-10** — rework of PR 1030: a plain MEDIUM line toasts again, as it did before, and only the titles are
  new. Was: "toasts only for what needs you or is done". Why: removing the MEDIUM leg was not asked for and took
  three callers' desktop road. Source: PR 1030 judge, item 1.
- **2026-12-14** — an Eindri (errand gimle-notify-opens-its-app): every notification opens the app it came
  from, a toast with no working target is refused instead of shown as `(no link)`, and a placeholder
  address is refused. Was: "A message with no target of its own opens the front" and "A message that can
  open nothing says so in its title". Why: a clicked house toast opened the template's placeholder host.
  Source: the operator's approved plan, steps 1-3; fix note
  `docs/fixes/notify/2026-12-14-a-notification-opens-its-app.md`.
- **2026-12-18** — an Eindri (errand rework-1300-d8defd5, PR #1300), for the operator. Added the
  macOS/Windows sender roads (stand-in proof), the toast picture and cleaned titles, the problem-page
  routing for a line with no target, and the `YMIR_NOTIFY_ICON` setting. Was: "either Omarchy's own
  `omarchy-notification-send` or `notify-send`" and no default page for a problem line. Why: a toast
  showed only "-a", titles carried machine noise, and a Mac or Windows seat showed nothing. Source:
  PR #1300 judge items 1, 3 and 5; fix note
  `docs/fixes/notify/unversioned-2026-12-18-toasts-readable-clickable-portable.md`.
