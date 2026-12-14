# A line reaches a session in the running Sessrúmnir

**Date:** 2026-12-14 · **Component:** seat

**What was wrong.** `bin/seat/sessrumnir-wire.sh` spoke only to the headless web shell. That shell is a separate
process that holds no live agent, so a line could not reach a session open in the app, and `seat_wire` from the
voice had nowhere to post.

**What changed.** The wire now speaks the running app's session door (a Unix socket in the app's config folder,
owner-only, added in the Sessrúmnir repository): list sessions, post a line into a named one, read the line and
the answer back. Every line is stamped with its sender (`bin/agents/msg-origin.sh`, `--from`), and the voice tool
passes its own stamp. With no socket the old bridge is used as before. A line queued behind a running turn is
reported as queued, not as read.

**Proved.** `bin/seat/sessrumnir-wire.sh --self-test` (now a gate). Live against a test instance of the app: a
stamped line was posted into a named session, read back, and the session's answer was read.
