# The picture judge's card cannot overwrite its media, where the card is read

**Date:** 2026-12-11 · **Component:** agents (pull request 1047, the judge's items 1 and 3)

## What was wrong

The picture judge is meant to look and report, yet its card allowed every write (`write: allow`) and every `ffmpeg`
command. `ffmpeg -y` overwrites its output, so sampling frames could overwrite the very clip being judged.

The first attempt at this fix overclaimed in two ways. `write` is not a permission key OpenCode knows: its file tool is
`edit`, so the card's `edit: deny` refused `judging.md` along with everything else, and the `write:` map beside it was
text nothing read. And the seat `agents.yaml.example` names for this figure runs Claude (`harness: claude`), whose
profile is built by role through `bin/seat/claude-seat.sh`; no Claude seat reads a card's permission block, so the note
promised a fence that was not there.

## The fix

- The card's block is OpenCode's own: `edit` is denied for every path except the judge's two outputs — `judging.md` and
  the shot ledger, each named bare and globbed. OpenCode applies the last pattern that fits, so the allows stand after
  the deny.
- `ffmpeg` runs without a prompt only as `ffmpeg -n …` (never overwrite); any other `ffmpeg` is outside the allow list.
- The card's Gates section says how far this reaches: the block binds where a harness reads it (OpenCode); a Claude seat
  is built from a role profile that never reads the card, and there the gate is the instruction that binds the judge.
- A new gate in the card says the judge never changes its media, and that sampled frames go to a scratch folder
  outside the episode.

## Proof

```
bash bin/gates/guards.sh --base origin/main              # the card's wards pass
opencode debug config | grep -A8 '"picture-judge"'     # OpenCode resolves what it reads
```

The second command, measured on this head, prints the agent's `permission` block as OpenCode holds it: `"edit": {"*":
"deny", "judging.md": "allow", "**/judging.md": "allow", "shot-ledger*": "allow", "**/shot-ledger*": "allow"}`, with no
`write` key. Measured on the head before this fix,
the same run held `"edit": "deny"` — a flat denial that refused `judging.md` — with the whole scoping carried in a `write`
map OpenCode keeps but never reads as a permission. A probe directory holding only the old card gave that output, so the
line is measured, not argued.

Said plainly, because it is the part the first note got wrong: nothing outside OpenCode enforces that block. On a Claude
seat the gate is the instruction, not a permission.

## CHANGE LOG

- **2026-12-11** — forseti (the heart's PR loop), for pull request 1047. Why: the judge's items — the claim outran its
  proof, the block named a key OpenCode does not read, and the Claude seat never reads the card at all. Source: the
  judge's rework comments on heads `1d9346df1` and `69dff2cb`.
- **2026-12-11** — forseti (the heart's PR loop), for pull request 1047: the note above is superseded in one part. Its
  "(never overwrite)" is wrong: `-n` guards output files, not ffmpeg's auxiliary writers, and seven of them are now
  denied. The correction, with the ffmpeg 9.0.2 measurement, is
  `2026-12-11-the-picture-judges-ffmpeg-cannot-overwrite-the-file-it-names.md`. This body is left as written, per
  RULES/06. Source: the judge's item on head `1aad367d5`.
