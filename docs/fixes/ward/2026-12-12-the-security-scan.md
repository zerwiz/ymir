# The security scan: the ward on one page per seat, with the mend

## What went wrong

The ward measured a great deal, but each part spoke alone. The audit printed a table, Vörðr wrote a report nobody
had opened in a month, the host watch had never run on the dev box, the box watch named culprits in notices, and the
watchtower answered on its own port. No screen put them together, and most remedies were prose, not a command.
Plan 259 §15.8 asks for a security scan as a read-only view over the ward, never a second scanner.

## What changed

- `bin/ward/security-view.py` reads the five sources and answers one document per seat: each source's state (live,
  cached with its age, down naming the road, not set naming what is missing) and each finding with severity, file or
  port, remedy, the mend command (where one house command mends it) and a look command. `--fleet` asks every other
  seat over the session scanner's ssh road. It runs no mend.
- `bin/ward/scanlib.py` holds what the three scans share: the home, the seat, the finding's shape, the fleet road.
- Hlidskjalf: `GET /api/scans/security` (`server/scans.ts`, kept five minutes, `fresh=1` measures again) and the
  *Scans* gate (`src/gates/Scans.tsx`, `src/styles/scans.css`), tokens only.
- Feature page: `docs/features/scans.md`.

## Proof

- `bin/ward/tests/test_security_view.sh` (gate `security-view`): 19 checks, fenced in a temp home with a fixture
  watchtower.
- `apps/hlidskjalf/server/scans.test.ts`: the door's command, its five-minute reading, `fresh=1`, down not kept.
- Run live on the dev box: 18 findings from four sources; the watchtower, not installed there, reads *not set*.
- The gate driven in Chromium over DevTools at 1440 and 390 px: no page errors, axe (WCAG 2.1 AA) clean, every
  control at least 44 px.

## CHANGE LOG

- 2026-12-12 — written with the scan (errand `bilskirnir-scans`, plan 259 track D).
- 2026-12-12 — the design steward's four fixes on #1072: a full 1 px border in the tone colour instead of a 3 px side
  stripe; the tab bar takes arrows, Home and End (roving tab index); an unknown age reads "age unknown"; sizes from
  the type scale (`--ymir-s-*`), and a red glyph in `--ymir-danger-text` (#1063). Screenshots retaken.
