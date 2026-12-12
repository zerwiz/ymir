## agents · unversioned · 2026-12-12 — the video door lands

### Why
Plan 316's video door was finished on 2026-11-17 on `eindri/video-always-answers` and never pushed into a pull request; `main` still read captions only. Found by plan 410 Part B.

### Files
- the errand's one commit, cherry-picked; `bin/gates/checks.d/9320-yt-transcript.sh`
- `docs/fixes/agents/unversioned-the-video-door-answers-every-time-and-the-media-dies-whe.md` (its CHANGE LOG)

### What
The commit is brought onto `main` unchanged except for its gate: `ci-verify.sh` now runs one file per gate, so the gate line became `checks.d/9320-yt-transcript.sh`. The branch's other sixty commits were a stale local base and are not brought.

### Verified
`bash bin/agents/tests/test_yt_transcript.sh`: 47 passed, 0 failed.

## CHANGE LOG

- **2026-12-12** — opened (errand land-or-retire, plan 410 Part B).
