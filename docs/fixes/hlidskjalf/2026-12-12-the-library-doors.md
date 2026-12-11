# Two read-only Library doors: the session scores and Gróa's update loop

**Component:** hlidskjalf · the House gate

## What was missing

Plan 259 §15.14 (track F) owed Bilskirnir's Library two read-only doors: the session scanner's scores, which only
`ymir sessions serve` answers on loopback, and Gróa's update loop — what is being proved, the last flip, how far behind,
its cost — which lived in a status script, a log and a link's time, with no one answer.

## What changed

- `server/house/rooms/80-sessions.ts` (new): a carrier over `ymir sessions serve` — only its routes and parameters pass
  (summary, failures, classes, lessons, a timeline), read-only, 15 s bound; not serving is a 503 with
  `serving: false` and how to raise it.
- `server/house/rooms/85-update.ts` (new): one answer from `release.sh status`, the `current` link's time, the process
  list, the proof ledger, `git ls-remote` plus the source tree's history, and Gróa's own log (ticks, steps, cost).
  `behind` is counted or *not known*, never 0; a failure to read main is not remembered.
- Both are server rooms only: `GET /api/house` lists them with their routes. No tab — the Library draws them.

## Proof

- `bun test server/house/ tests/house-cloth.test.ts`: 72 pass. The new tests: only the scanner's routes pass, the scores
  come through from a stand-in `serve`, a door that is not serving answers 503 and how, the routes are read-only; Gróa's
  ticks with seconds, exit, `from → to` and steps; a tick cut off mid-run has no seconds (never 0); the release status
  read.
- On heimdall: `GET /api/house/update` named release `abee88208e13`, flipped 2026-12-11 18:29 UTC, seven kept releases
  all proved, nothing proving now, **3 commits behind** main, Gróa's last tick 11 s exit 128 (`e919e6ef5 → e919e6ef5`),
  mean 479 s over five timed ticks, the longest step `pin-deploy` 25 s. `GET /api/house/sessions` answered
  `serving: false` — the scanner is not serving on heimdall (no database URL) nor, measured over ssh, on the heart (no
  listener on 27431). That is the honest state today.

## Not done

- The session scores were proved against a stand-in; no `ymir sessions serve` runs anywhere yet to prove them live.

## CHANGE LOG

- 2026-12-12 — the worker of errand Bilskirnir track C: written with the change.
