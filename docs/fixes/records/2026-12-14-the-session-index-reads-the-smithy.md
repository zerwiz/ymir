# The session index reads the smithy's runs

**What was missing.** `ymir sessions scan` read every harness's transcripts but not `smidja.db`, so a failure inside a
factory run never showed beside the same failure elsewhere (plan 368; the mapping is in `docs/factory/README.md`).

**The fix.** A sixth adapter, `smidja`: one session per run, and a failed tool call, gate or phase is a failure. It
reads new rows only; a phase still running is read again until it ends. `SMIDJA_DB` names another database.

**Proof.** `tests/test_sessions_index.sh` (24/0; the new cases failed before).
