# The picture judge's ffmpeg cannot overwrite the file it names, `-n` or no `-n`

**Date:** 2026-12-11 · **Component:** agents (pull request 1047, the judge's item on head `1aad367d5`)

**This note corrects two earlier ones.** `2026-12-11-the-picture-judges-card-cannot-overwrite-its-media-where-it-is-read.md`
says `ffmpeg` runs unprompted only as `ffmpeg -n …`, "(never overwrite)", and the card's Gates section repeated it as
"an existing file is never overwritten". Both claims are false as written, and this note is the correction; the two
earlier notes are left as they were written, per RULES/06.

## What was wrong

`-n` guard **output files**. It says nothing about the options that open a *named file of their own* before any output
file is created: `-progress`, `-vstats`, `-vstats_file`, `-passlogfile`, `-dump_attachment`, `-sdp_file`,
`-print_graphs_file` and `-report`. Those truncate or extend the path they are handed, whatever `-n` says. Handed the
clip being read, they destroy the very media the judge is meant never to touch.

Measured on ffmpeg 9.0.2 (`bin` from `nixpkgs#ffmpeg`), on throwaway clips:

| command | clip before | clip after |
|---|---|---|
| `ffmpeg -n -i clip.mp4 -progress clip.mp4 -f null -` | 3459 bytes | **0 bytes** |
| `ffmpeg -n -i clip2.mp4 -vstats_file clip2.mp4 -f null -` | 3459 bytes | **1330 bytes** |
| `ffmpeg -n -i clip4.mp4 -print_graphs_file clip4.mp4 -f null -` | 2834 bytes | **5617 bytes** |

`-report` writes `ffmpeg-<date>.log` into the current directory, and `-sdp_file` / `-dump_attachment` write the path they
name; none of them consults `-n`. The judge's item named five of these; the probe found the whole set is eight, and
`-print_graphs_file` — not in the item — grew a clip.

## The fix

- Seven last-match denies sit after the `ffmpeg -n *` allow, where OpenCode's last matching rule decides:
  `ffmpeg *-progress*`, `ffmpeg *-vstats*`, `ffmpeg *-passlogfile*`, `ffmpeg *-dump_attachment*`, `ffmpeg *-sdp_file*`,
  `ffmpeg *-print_graphs_file*`, `ffmpeg *-report*`. `-vstats` also covers the bare form that writes `vstats_*.log`
  into the working directory.
- The allow itself is unchanged: sampling frames into a scratch folder still runs without a prompt.
- The card's Gates section no longer says an existing file is never overwritten. It says `-n` guards output files
  alone, names the eight auxiliary writers, and says they are denied.

## The class, swept

The fault was "a command that can write, allowed unprompted". Besides the seven ffmpeg writers, the same run measured
that the remaining write roads are already closed or already guarded:

- a plain output file, the `tee` muxer, `image2 -update 1` and `segment` all refuse to touch an existing file under
  `-n` (measured: `Error opening output file`, file unchanged);
- `ffprobe -o` and any shell redirect (`>`/`2>`) are already denied by the earlier fix, and `find`, `rg` and the git
  readers already ask.

## Proof

`bash tests/test_picture_judge_card.sh` (new) holds the block: it parses the card's front matter, judges real
command lines with OpenCode's own matcher, and refuses if any named-file option slips past the allow. `29 passed, 0
failed`.

`opencode --pure debug agent picture-judge` (OpenCode 1.18.31) resolves the block in this order, last match first:

```
bash allow ffmpeg -n *
bash deny ffprobe *-o *              bash deny *>*
bash deny ffmpeg *-progress*         bash deny ffmpeg *-vstats*
bash deny ffmpeg *-passlogfile*      bash deny ffmpeg *-dump_attachment*
bash deny ffmpeg *-sdp_file*         bash deny ffmpeg *-print_graphs_file*
bash deny ffmpeg *-report*
```

Every pattern above was checked against real command lines with OpenCode's own matcher (`*` becomes `.*` under the `s`
flag, so it crosses `/`), and the verdicts come out as intended:

| command | verdict |
|---|---|
| `ffmpeg -n -i /media/ep/clip.mp4 -progress /media/ep/clip.mp4 -f null -` | deny |
| `ffmpeg -n -i /media/ep/clip.mp4 -vstats_file /media/ep/clip.mp4 -f null -` | deny |
| `ffmpeg -n -i /media/ep/clip.mp4 -print_graphs_file /media/ep/clip.mp4 -f null -` | deny |
| `ffmpeg -n -i /media/ep/clip.mp4 -f null -` | allow |
| `ffmpeg -n -i /media/ep/clip.mp4 -vf fps=1 /media/scratch/f_%03d.png` | allow |

## CHANGE LOG

- **2026-12-11** — forseti (the heart's PR loop), for pull request 1047. Why: the judge's item on head `1aad367d5`
  measured `ffmpeg -n … -progress` emptying the clip it was reading, so the earlier notes' "(never overwrite)" was
  false as written. Source: that verdict; the ffmpeg 9.0.2 probe above.
