# The heavy-build guard covers every pre-tool seam, and the cleanup proof refuses an unreachable host

**What was wrong.** This corrects `unversioned-2026-12-25-apks-build-elsewhere-and-the-heart-refuses-gradle.md`
(RULES/06: a fix note is append-only, so the correction is a new note):

- The heart's heavy-build guard was wired only into Claude's `claude-pretool.sh`. Pi's `tool_call` seam, Codex's
  `.codex/hooks.json` PreToolUse and OpenCode's pre-tool plugin did not call it, so Gradle still ran unguarded beside
  those harnesses. Pi's shared checker path also pointed at `bin/` instead of `bin/gates/checks/`.
- `utgard-apk.sh`'s `cleanup_proof` and `--cleanup-check` ignored a failed ssh: an unreachable host printed nothing and
  read as clean. `utgard-remote.sh --cleanup-check` had the same fault.
- `docs/features/utgard-boxes.md` claimed one ssh connection for the APK run (there are two: the shared ControlMaster
  and the separate build stream), and it still carried four dated sections after its CHANGE LOG.

**The repair.**

- `bin/forge/heavy-build-guard.sh` gained `hook`, which reads a JSON pre-tool payload (`tool_input.command`) on stdin;
  `.codex/hooks.json` now registers it in PreToolUse, Pi's `syn-turnend-guard.ts` runs it from `tool_call` (with the
  checker path fixed), OpenCode's `syn-pretool-check.js` lists it, and the worker/judge Claude profiles and Cursor's
  hook file carry it.
- `utgard-apk.sh`'s `cleanup_proof` returns the remote/docker rc; every caller (including `--cleanup-check` and the
  build/failure proofs) treats a non-zero proof as failure and exits 4. `utgard-remote.sh --cleanup-check` propagates
  the remote rc instead of printing clean on an unreachable host.
- `docs/features/utgard-boxes.md` folded the dated sections into the body, moved the stray 2026-12-17 (later 2) entry
  into the CHANGE LOG and corrected the ssh claim to two connections.

**Test.** `bash bin/forge/tests/test_heavy_build_guard.sh` (seam wiring for Claude, Codex, Pi, OpenCode, Cursor, the worker/judge
profiles and the stdin hook), `bash bin/forge/tests/test_utgard_apk.sh` (unreachable host and failed proof exit 4) and
`bash bin/forge/tests/test_utgard_remote.sh` (unreachable cleanup check).

## CHANGE LOG

- **2026-12-25** — forseti seat, errand rework-1319-59f4bd9: written for the judge's rework items on PR #1319.
