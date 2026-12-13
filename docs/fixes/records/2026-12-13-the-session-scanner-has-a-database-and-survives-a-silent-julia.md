## records · 2026-12-13 — the session scanner has a database, and survives a silent julia

**Cause.** The vault is the same on every seat, so the heart's database address in it would have made every seat write
to its own loopback. A night on which julia did not answer left no ticket. A heart with no database of its own had
none to be given.

**Fix.** A seat takes the database address from the hoard only when it is the heart. When julia does not answer,
the night's failures are filed unscored, by error kind, and the job succeeds. `deploy/compose/sessions-db.yaml` is the
heart's database: loopback only, 256 MB.

**Proof.** `PYTHONPATH=src python3 -m unittest ymir_runtime.tests.test_sessions_scan`.
