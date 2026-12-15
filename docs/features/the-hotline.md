# Hófvarpnir — the one door that tells you what happened

**What it is.** `bin/notify/send.sh` — **Hófvarpnir**, Gná's horse: she rides it over sea and air,
and every rider in the house sends by the same mount. It is the single door every system calls when
it has something to say. Before it, each feature invented its own spout — a desktop popup, a file, or nothing — and
sixteen of twenty events in the house reached nobody.

**What you need.** Nothing for the first three legs. The pocket needs Gotify or ntfy (see
[the guardian](the-guardian.md)); Telegram needs the bot paired and `TELEGRAM_OWNER_ID` in the vault.

**The command**

```sh
bin/notify/send.sh --source snotra --severity HIGH --message "sign-off: Anna confirmed" \
  [--key <stable-id>] [--record <id>] [--ask] [--dry-run] [--no-telegram]
```

```
legs[5]{leg,when,what_it_reaches}:
  "Runes","always","the record — it must not depend on delivery"
  "the arm","MEDIUM+","a wake appended to .wake-queue: the live session sees it between turns"
  "the desktop","MEDIUM+ (not at 03:00)","ymir-say.sh — the room you are in"
  "the pocket","HIGH+","Gotify/ntfy through the guardian's own ladder, budget and quiet hours"
  "Telegram","HIGH+, or --ask","the Bot API directly — it works with **no session running**"
```

**What it refuses to do.** It will not let one `--key` speak twice inside an hour (a timer cannot
spam you), and it collapses a source louder than eight events an hour into one line, said once that hour.
The events behind it are written to the record and counted, and the next line carries the count. A channel that
cries wolf gets muted, and a muted channel is a dead one.

**The severity policy**, in one line each: `INFO` is a record only · `MEDIUM` reaches the session and
the screen · `HIGH` adds the pocket and Telegram · `CRITICAL` also bypasses quiet hours.

**Who calls it today.** The guardian (Garmr), the inbox watcher, and the calendar watch
(`bin/time/calendar-watch.sh`, every five minutes, one reminder fifteen minutes before a meeting and
one at five). A cron failure, a Trello due date and the rest follow in plan 100.

**If it does not work.** `--dry-run` prints the decision and all five legs; a `0` on a leg means that
leg did not answer. If everything is `0`, the message was still written to Runes — the door fails
loudly rather than silently.

## An alert reaches an agent (2026-11-21)

A HIGH or CRITICAL line is no longer only a bot post. The door hands it to the **arm holder that owns it**, as that
agent's turn, and the agent answers you in the chat with one message and three buttons: look, fix, and silence for
a day.

- **Who owns it.** The machine named in the line. Override per source in `<home>/config/notify-owners.conf` (copy
  `.agents/config/notify-owners.conf.example`).
- **When the owner's arm is dead.** The heart's arm holder takes it, and the line says *handed to the heart*.
- **When no agent answers.** The raw line is posted after 10 minutes (`YMIR_NOTIFY_ANSWER_MIN`), marked *no agent
  answered*. With no arm anywhere it is posted at once.
- **One line an hour.** The same alarm says one line per hour per machine, CRITICAL too, and the next line counts the
  repeats: `(repeated 3× since the last line)`.
- **A failing cron row says why.** The notice carries the row's own last stderr lines, not `no output`.

The commands an agent (or you) can run:

```
bin/notify/send.sh --answered <alert-id> --on <machine>          # an agent answered: withdraw the raw post
bin/notify/send.sh --silence '<group>' --hours 24 --on <machine> # no line from this alarm for a day
bin/notify/send.sh --flush-due                                   # post every held line whose wait is over
```

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-11-21** — the owner road: an alert reaches an agent as a turn; one line an hour with a count; a cron row says why it failed.
- **2026-12-15** — the collapse line is said once per source per hour, not once per event (errand sindri-garmr-s-judge-floods-the-27329e6c, after a flood of about 60 wakes).
