# The picture judge cannot overwrite its media

**Date:** 2026-12-11 · **Component:** agents (pull request 1047, the judge's item 1)

## What was wrong

The picture judge is meant to look and report, yet its card allowed every write (`write: allow`) and every `ffmpeg`
command. `ffmpeg -y` overwrites its output, so sampling frames could overwrite the very clip being judged.

## The fix

- `write` is denied everywhere except `judging.md` and the shot ledger, the judge's two outputs.
- `ffmpeg` runs without a prompt only as `ffmpeg -n …` (never overwrite); any other `ffmpeg` asks.
- A new gate in the card says the judge never changes its media, and that sampled frames go to a scratch folder
  outside the episode.

## Proof

```
bash bin/gates/guards.sh --base origin/main     # the card's wards pass
```

## CHANGE LOG

- **2026-12-11** — forseti (the heart's PR loop), for pull request 1047. Source: the judge's rework comment on head
  `1d9346df1`.
