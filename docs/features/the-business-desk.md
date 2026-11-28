# The business desk

## What it is

Your business agent, running on the heart. It has its own Telegram bot, reads your business mail, summarises it and
writes drafts. It sends nothing: you send a draft yourself, through the letters gate.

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

## What the desk can reach

Memory, a task list, questions, and the mail handed to it. No terminal, no files outside its own place, no web, no
sending. Only your account, only in a private chat. Its only commands are `/help`, `/new` and `/stop`.

## The hall's window from another machine

The hall has no sign-in, so it listens on the heart's loopback only. From your machine:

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
systemctl --user disable --now business-telegram business-hall
```

Remove `mail.route` to give business mail back to the arm.

## CHANGE LOG

- 2026-11-28 — first written.
