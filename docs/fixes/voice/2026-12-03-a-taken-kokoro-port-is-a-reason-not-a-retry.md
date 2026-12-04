# A taken Kokoro port is a reason, not a retry

## What went wrong

Another program held Kokoro's port (8765). The engine loads its model before it binds, so every start spent
60 s and about 12 CPU-seconds, failed with Errno 98, and `Restart=always` began again: one failed start about
every 70 s, from 2026-11-25 to 2026-12-03.

## What changed

`kokoro-serve.service` runs `bin/voice/kokoro-serve-start.sh`, which looks at the port first. Taken, it names
the holder in one journal line and exits 75; `RestartPreventExitStatus=75` in the drop-in ends the retries. The
start-post wait also gives up at once when the engine has already exited.

## Proof

`bin/voice/tests/test_kokoro_serve_start.sh`, and a transient unit with `Restart=always` against a held port:
`NRestarts=0`, `ExecMainStatus=75`, the holder named in the journal.

## CHANGE LOG

- 2026-12-03 — written with the fix.
