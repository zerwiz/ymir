# Raise your own Valaskjálf — the fleet's command hall

## What it is

One page that shows your whole fleet: who holds each seat, what is running, what needs you, the open pull
requests, and a room where you write to your agents and read their answers. It is an app in its own repository,
[`zerwiz/valaskjalf`](https://github.com/zerwiz/valaskjalf).

## What you need

- Linux with `git` and Python 3.10 or newer;
- Ymir installed, with your private home;
- to open it from your phone or another computer: a sign-in gate in front of it. The hall listens only on its own
  machine.

## Steps

1. `bin/apps/apps.sh install valaskjalf`
2. Open `~/.config/valaskjalf/valaskjalf.env` and set `VALASKJALF_OPERATOR=` to the user name your sign-in gate
   sends. Until you do, nobody gets in.
3. Keep it running:
   ```
   cp ~/.local/share/ymir-apps/valaskjalf/current/valaskjalf.service.example ~/.config/systemd/user/valaskjalf.service
   systemctl --user daemon-reload && systemctl --user enable --now valaskjalf
   ```
4. Put your gate in front of it, and turn on the room for agent chat: both are in the app's own
   [setup page](https://github.com/zerwiz/valaskjalf/blob/main/docs/raise-your-own.md).

## What you should see

`curl -s 127.0.0.1:8495/health` prints `ok`. In the browser, after signing in, every panel says whether what it
shows is live, old, unreachable or not set up yet.

## Later

`bin/apps/apps.sh update valaskjalf` takes the newest version; `bin/apps/apps.sh rollback valaskjalf` goes back.

## CHANGE LOG

- **2026-12-11** — written by errand `valaskjalf-408` (pull request 1048); this CHANGE LOG added by forseti (the heart's PR loop) for RULES/06. Source: the PR body and plan 408.
- **2026-12-12** — restored by errand `valaskjalf-light` with the register row (the gather of #1048 was reverted). Source: plan 408 part A.
