# The business desk

## What it is

Your business agent, running on the heart. It has its own Telegram bot, reads your business mail, summarises it and
writes drafts. A letter leaves only after your yes to that letter, through the letters gate. The hall's window can be
opened from a browser or phone behind your team suite's sign-in.

## What you need

- A heart with Ymir, [Hermes](https://github.com/NousResearch/hermes-agent) and the business hall installed.
- A new bot from Telegram's `@BotFather`. The desk may not share a bot with anything else.
- Your numeric Telegram id.
- A model provider. Optionally a hosted speech provider; without one the desk is text only.

## Switch it on

1. In your home, set your id in `hodd/identity/operator.yaml`:

   ```yaml
   telegram:
     user_id: 123456789
   ```

2. Put the bot token in `hodd/secrets/business.env`, sealed the way your other secrets are:

   ```
   BUSINESS_TELEGRAM_BOT_TOKEN=<the token>
   ```

3. Write `config/business.yaml` in your home:

   ```yaml
   app: bilskirnir          # the app that is your business hall
   hall:
     env:
       BILSKIRNIR_DESKTOP: "0"
       BILSKIRNIR_DESK: orgo   # no desk container on this machine
   # model: {default: <model>, provider: <provider>}   # absent: what the hall's assistant already uses
   # model_keys: [NAME_OF_A_KEY]                       # copied from the secrets file
   ```

4. On the heart:

   ```bash
   bin/apps/apps.sh install bilskirnir
   bin/business/desk.sh status
   bin/business/desk.sh walls
   bin/business/desk.sh install
   sudo loginctl enable-linger "$USER"
   ```

5. Write to the bot. When it answers, move the mail to it by adding to `config/business.yaml`:

   ```yaml
   mail:
     route: desk
   ```

   The mail job (`bin/time/nornir-job-gna-mail.sh`) must run on the heart. Elsewhere, business mail waits unmarked.

## Voice

Any hosted provider your Hermes supports. Keys go in the secrets file, by name.

```yaml
voice:
  stt: {provider: <name>, key: <KEY_NAME>, settings: {model: <model>}}
  tts: {provider: <name>, key: <KEY_NAME>}
```

A voice note is then heard, and answered in voice. Providers that run a model on the machine are refused.

## Your Gmail

The mail desk reads your mailbox with your own Google consent (`bin/mail/connect.sh google`), read-only. With letters
off, nothing is written to Gmail. Check on the heart:

```bash
bin/mail/connect.sh google --check
systems/snotra/services/letters/mail-send.sh status
```

## Sending a letter

Add to `config/business.yaml`:

```yaml
letters:
  mode: ask                                  # default: off
  labels: {yes: Skicka, "no": Skicka inte}   # your words on the two buttons
```

Each new draft is then put in your Gmail drafts and shown to you whole, with two buttons. A yes approves those exact
bytes and sends that one letter. A letter changed after you saw it does not leave: it is shown again. A no keeps it in
Gmail drafts. The same letters wait on the web page `/letters`.

A draft written somewhere else, such as a draft block you edited in Bilskirnir, is handed to the same gate:

```bash
bin/business/desk.sh letter hand draft.md bilskirnir   # or "-" to read the draft from stdin
```

The draft needs one address on its `To:` line, a `Subject:` line, and words. Handing puts it on the desk's outbox and
shows it to you like any desk draft. It never sends: only your yes does.

## Calendar and other business notices

```yaml
notices:
  sources: [calendar, people, trello]
```

A plain notice from a listed source goes to the desk's bot instead of the arm. A notice with buttons keeps its usual
road. If the desk cannot take it, it goes the usual road, so a reminder is not lost.

## The web face

It uses the sign-in your team suite already runs (a `forward_auth` bridge with a per-app rules file). The desk adds no
login of its own. The hall stays on loopback.

```yaml
web:
  host: hall.example.org                 # the hall's own name
  bridge: <address>:<port>               # the sign-in bridge, at an address of this same machine
  rules: ~/path/to/app-rules             # the bridge's per-app rules file
```

1. Add one line to that rules file: `hall.example.org: <your address>`. The desk stays down without it.
2. `bin/business/desk.sh install`
3. Point a tunnel or the suite's edge at `127.0.0.1:8498` for that name. Never at the hall's port.

The sign-in's session cookie must cover the name, so use a name under the same domain as the sign-in.

## What the desk can reach

Memory, a task list, questions, and the mail handed to it. No terminal, no files outside its own place, no web, no
send tool. Only your account, only in a private chat. Its only commands are `/help`, `/new` and `/stop`.

## The hall's window over ssh

Without the web face, reach the hall from your own machine:

```bash
bin/business/desk.sh door        # then open http://127.0.0.1:8787
```

This needs ssh to the heart. Stop a hall running locally first, as both use the same port.

## If it does not work

- `bin/business/desk.sh status` names what is missing.
- `journalctl --user -u business-telegram -n 50`
- **REFUSED — past the wall.** Your Hermes gives the desk a tool it must not have. It stays down until that is fixed.

## Switch it off

```bash
systemctl --user disable --now business-web business-telegram business-hall
```

Remove `mail.route` to give business mail back to the arm.

## CHANGE LOG

- 2026-11-28 — first written.
- 2026-11-28 — letters after a yes, the web face behind the suite sign-in, business notices.
- 2026-12-12 — errand bilskirnir-hands (plan 259 track D): `letter hand`, a draft from elsewhere into the letters gate.
