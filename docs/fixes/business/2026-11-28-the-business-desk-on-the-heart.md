# business · 2026-11-28 — the business desk on the heart

## Files
- `bin/business/` — new: `desk.sh`, `desk.py`, `mail_mcp.py`, `plugin/`, `tests/test_desk.py`
- `.agents/config/units.yaml` — `business-hall`, `business-telegram` (heart only)
- `bin/mail/gna_notify.py` — the business route
- `bin/gates/checks.d/0556-business-desk.sh`

## Why
Business mail reached only the arm, the business hall had no supervised service, and no bot answered for the business.

## What changed
- Two units for the heart. Each ends cleanly while the home holds no `config/business.yaml` or no token.
- The bot runs in a Hermes home of its own, rendered on every start, with its own place outside the home's
  repository. It is given memory, a task list, questions and five mail tools. It is given no terminal, file, web,
  code, schedule or skill tool, and no way to send mail.
- Before the gateway starts, the desk asks `hermes tools list` for each platform. A tool past the wall stops it.
- One Telegram account is allowed, from `hodd/identity/operator.yaml`. A bot another reader holds is refused.
- Speech takes any hosted provider, or none. A provider that runs a model on the machine is refused. With none, a
  voice note gets a fixed answer that voice is off.
- With `mail.route: desk`, Gná hands business mail to the desk and gives the arm no mail text. Mail from the
  house's own addresses stays a house wake. A failed delivery tells the operator once, wakes the arm once with the
  reason, and stays pending. Without the route, nothing changes.

## Not done here
- The hall is not opened to the tailnet by HTTP: it has no sign-in. `desk.sh door` reaches it by ssh.
- Calendar and the sending of letters are unchanged.

## Proof
`python3 bin/business/tests/test_desk.py` · `python3 bin/mail/tests/test_gna.py` ·
`bash bin/engine/tests/test_units.sh`.

The tests use a stand-in Hermes and a stand-in Telegram. The rendered home was **not** run against a real Hermes, a
real bot, a real mailbox or the heart. A hand-written config with an explicit Telegram tool list was resolved by
Hermes v0.22.6 to `clarify`, `memory`, `todo_list`. The same run showed that a platform with no explicit list gets
many tools, which is why the desk names every platform; those two named lists are not yet resolved by a real Hermes.
The walls check reads `hermes tools list`, so a tool Hermes does not print there is not seen by it.

## Appended 2026-11-28 — letters, the web face and notices

The sections above stand as written; these three points of "Not done here" are now built.

- **Letters** (`letters.py`): with `letters.mode: ask`, a desk draft goes into Gmail drafts through `mail-send.sh`,
  is shown whole with two buttons (and on `/letters`), and is sent only after a yes, bound to those bytes by
  `snotra-approve.sh`. The model cannot call it: a tap or the page does.
- **Web face** (`web.py`, unit `business-web`): a loopback proxy that asks the team suite's sign-in bridge, admits only
  the operator's address, refuses `/mcp`, and stays down unless the bridge's rules file names that address alone for
  the app. The hall stays on loopback; a tunnel dials the proxy.
- **Notices** (`bin/notify/send.sh`): plain notices from the sources in `notices.sources` go to the desk's bot.

**To settle:** the contract line "no tunnel to a hall port" is kept to the letter (the tunnel dials the proxy), but the
hall becomes reachable from outside behind a sign-in. The contract text is not amended here.

**Proof:** `python3 bin/business/tests/test_desk.py` (stand-in Gmail gate, bot and Hermes). `caddy validate` accepted
a rendered proxy file (`caddy:2-alpine`). The proxy was not run against a real sign-in bridge; no real letter was
drafted or sent; the `notify/send.sh` hunk was not run.

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
