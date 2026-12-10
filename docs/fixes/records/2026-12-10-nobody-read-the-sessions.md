# Nobody read the sessions, so the same tool calls kept failing on every machine

**Date:** 2026-12-10 · **Component:** records · **Found by:** plan 368, "The build" (the data architecture map, §6 and §8)

## What broke

The seat index of 2026-11-24 reads one machine for one person. Nothing gathered the fleet's tool calls, so the
failure rate was measured once, by hand, and went stale the same day.

## The fix

`src/ymir_runtime/sessions/`, behind the same `ymir sessions` door:

- `collect` reads Claude Code, Codex and pi logs through the vendored `session-scan` 0.1.0 (`tools/session-scan/`),
  incrementally: the last complete line per file, and each (session, event) once. Only executed tool calls count, and
  only scripts a command really ran.
- `ship` sends the lines over ssh to `ingest` on the heart, whose Postgres stays on loopback. The schema
  (`session`, `event`, `failure`) is keyed (seat, sid, event id) and safe to run again.
- `report`, `score` (julia through `tools/jev`), `nightly` (one skuld ticket per cause class, a weekly lesson in the
  well) and `serve` (a read-only loopback API).

One adapter was needed: `session-scan` 0.1.0 reads current Codex logs but sees none of their failures, because Codex
now answers in content blocks that say `Script failed` (`tools/session-scan/read.mjs`).

The planned Grafana dashboard was dropped during the build: the view belongs in Gimlé, which will read the API.

## The test

`src/ymir_runtime/tests/test_sessions_scan.py`: written first and seen failing. It covers the offset (no call counted
twice, a half-written line waits), executed against merely named, the vault, redaction, all three harnesses, and the
real SQL against a throwaway Postgres, run twice. It also unpacks the reader tarball with and without `tarfile`'s
`filter=` argument, which Python before 3.12 may not have (macOS 3.9.6); without it, each member is checked and a path
outside the target or a link is refused.

## Not done

julia is a weak classifier here (7 of 9 causes on clear cases; its risk answer is not usable). The second half of the
plan's reward variable, errands that reach a sealed PR, is not measured.

## CHANGE LOG

- 2026-12-10 — written with the fix.
- 2026-12-10 — errand rework-1029: the unpack works without `tarfile` filters, and `tools/jev/score-failures.ts` has
  its consumer line in `dead-code.allow`; the judge's two items on PR #1029.
