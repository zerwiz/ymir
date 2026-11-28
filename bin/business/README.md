# bin/business — the business desk

The business hall on the heart, its own Telegram bot, its mail and its walls.
Page: [docs/features/the-business-desk.md](../../docs/features/the-business-desk.md).

| File | What it does |
|---|---|
| `desk.sh` | the one door: `status`, `render`, `walls`, `telegram`, `hall`, `web`, `letter`, `notice`, `mail-test`, `install`, `door` |
| `letters.py` | a draft to Gmail, shown with two buttons, sent only through the letters gate after a yes |
| `web.py` | the web face behind the house sign-in, and the `/letters` page |
| `desk.py` | configuration, the walled Hermes home, the walls check, both services, mail delivery |
| `mail_mcp.py` | the only tools the desk holds for mail: read what was handed to it, write drafts. It cannot send |
| `plugin/` | the door seated into the desk's Hermes home: operator's private chat only; voice off said plainly |
| `tests/test_desk.py` | the proofs, against a throwaway home, a stand-in Hermes and a stand-in Telegram |

Which app, bot, model and speech provider are used is the operator's, in `<home>/config/business.yaml`.

## CHANGE LOG

- 2026-11-28 — first written.
- 2026-11-28 — letters after a yes, the web face behind the suite sign-in, business notices.
