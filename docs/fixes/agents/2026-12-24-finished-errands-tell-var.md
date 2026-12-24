# 2026-12-24 · agents: a finished errand tells the Vár seat directly

**Component:** `bin/agents/eindri-acclaim.sh`, `bin/agents/tests/test_finish_tells_var.sh`,
`bin/gates/checks.d/0383-finish-tells-var.sh`, `docs/features/rodd-the-voice.md`.

**What was wrong:** when a worker finished an errand it wrote its report, woke the arm holder's queue and spoke into
the arm holder's pane — but the Vár seat only learned of it by reading panes or asking the arm. The terminal act did
not tell her.

**The fix:** when `eindri-acclaim.sh` files a terminal word (`done`, `failed`, `unproven`, `needs-decision`) it also
sends one line to Vár through the one door, `bin/agents/reply.sh --to-rodd`, carrying the errand id, the verdict and
any pull request link. The line lands in her room and her watcher wakes her window; it never writes the arm holder's
wake queue. It is one line per terminal word (repeated calls stay quiet), best-effort-but-loud: if no arm is held the
errand still closes and the warning says the Vár seat was not told. `YMIR_NOTIFY_VAR=off` is the switch.

**Tests:** `bash bin/agents/tests/test_finish_tells_var.sh` (9 checks: notify on close, sender, verdict, one line,
repeated silence, off switch, pull request link, no-arm warning and no write); gate `0383-finish-tells-var.sh`.
