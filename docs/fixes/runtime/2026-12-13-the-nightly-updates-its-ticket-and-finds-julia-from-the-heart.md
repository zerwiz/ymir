## runtime · 2026-12-13 — the nightly updates its ticket, and finds julia from a machine with no rail

**Cause.** `ymir sessions nightly` created one ticket per cause class and then never wrote to it again, so a class
that got worse looked the same as one that had stopped. `score` took julia's address only from the environment, so
a heart without its own `julia-1` could not be pointed at another machine's from a scheduled job. It sent no key when
only the rail's `LLAMA_SWAP_API_KEY` was set, and its refusal printed a line of source code instead of the reason.

**Fix.** The digest adds the night's counts to the class's ticket as one comment a day (`class_ticket.noted`).
`score` reads `JEV_LOCAL_URL` from the hoard too, falls back to `LLAMA_SWAP_API_KEY`, and reports the error's own line.

**Proof.** `PYTHONPATH=src python3 -m unittest ymir_runtime.tests.test_sessions_scan`.
