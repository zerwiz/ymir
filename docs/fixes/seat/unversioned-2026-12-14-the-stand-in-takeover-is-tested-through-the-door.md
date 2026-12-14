## seat · unversioned · 2026-12-14 — the stand-in takeover is tested through the door that refused it

A judge on #1205 found the guard in `bin/voice/rodd-arm.sh hold` claimed but unproven: the lock module's own cases in
`bin/seat/tests/test_lock_standin.sh` exercised `lock acquire`, never the verb a session actually runs to take the helm.
A rule proved at one layer and assumed at the next is how the refusal came back after the first fix.

### What changed

- `bin/seat/tests/test_lock_standin.sh` now runs `rodd-arm.sh hold` itself, from a process whose `comm` is `pi`, as a
  harness runs it (`BROKK_SESSION_PID` names that session; `YMIR_ROLE` stands in for the fleet registry, so the holder
  gate resolves on a machine that carries no home):
  - the session **takes** the helm the stand-in held;
  - it **still refuses** a stand-in with a live `<lock>.child` — the arm really is behind it;
  - it **takes** the helm past a `<lock>.child` that is only a dead pid (a stand-in that restarted once leaves exactly
    that record).
- A **control** runs the same takeover from `origin/main`'s own `rodd-arm.sh`, in a shadow root, and requires the
  refusal. The fault is shown, not claimed. The control retires itself — it prints a skip — once `origin/main` carries
  the guard, or when the clone has no base branch to read, so it can never turn red on a merged tree.

The change it proves is the one recorded in
`docs/fixes/seat/unversioned-2026-12-14-the-stand-in-gives-the-lock-to-a-session.md`; this note is the correction that
adds the door-level proof, as `docs/fixes/` keeps one note per change and a correction cites the note it corrects.

Test: `bash bin/seat/tests/test_lock_standin.sh` — 11 cases, the door's three and the control among them; the gate row
is `bin/gates/checks.d/9347-lock-standin.sh`.
