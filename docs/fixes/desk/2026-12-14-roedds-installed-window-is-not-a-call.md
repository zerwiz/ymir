# Rödd's installed window no longer counts as a call

**Date:** 2026-12-14 · **Component:** desk

**What was wrong.** `bin/desk/in-call.sh` ignores the house's own voice clients, but the installed Rödd window names
its microphone stream `ymir-rodd`, which was not on the list. While the window listened, every guarded act was refused
as if the operator were in a call.

**What changed.** `ymir-rodd` is on the ignore list. A real call beside the window still holds.

**Proved.** `bin/desk/tests/test_in_call.sh`.
