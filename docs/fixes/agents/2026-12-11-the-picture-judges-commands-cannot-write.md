# The picture judge's unprompted commands cannot write

**Date:** 2026-12-11 · **Component:** agents (pull request 1047, the judge's item on head `9eb55e417`)

## What was wrong

The card scoped the judge's file tool to its verdicts, but its unprompted shell allows could still delete or overwrite
the media it judges: `find` (`-delete`, `-exec`, `-fprint`), the git readers (`--output=<file>`), `rg` (`--pre`) and
`ffprobe` (`-o <file>`). A shell redirect after any allowed command (`cat x > clip.mp4`) could too.

## The fix

- `find`, `rg`, `git diff`, `git log` and `git show` are no longer allowed unprompted; they fall back to `"*": ask`.
- Two denies come last, where OpenCode's last matching rule decides: `ffprobe *-o *` and `*>*`.

## Proof

`opencode --pure debug agent picture-judge` (OpenCode 1.18.31), the bash and edit rules in order:

```
edit deny *              edit allow judging.md     edit allow **/judging.md
edit allow shot-ledger*  edit allow **/shot-ledger*
bash ask *               bash allow ls *           bash allow grep *        bash allow cat *
bash allow ffprobe *     bash allow ffmpeg -n *    bash allow mkdir *       bash allow git status*
bash deny ffprobe *-o *  bash deny *>*
```

## CHANGE LOG

- **2026-12-11** — forseti (the heart's PR loop), for pull request 1047. Source: the judge's verdict on `9eb55e417`;
  the rework errand `rework-1047-9eb55e4` died with the pane server (systemd-oomd, 20:36) before it changed anything.
- **2026-12-11** — forseti (the heart's PR loop), for pull request 1047: the rule listing in *Proof* is the state at
  `9eb55e417` and gains seven more denies after it (`ffmpeg *-progress*` and the other writers that open a named file
  whatever `-n` says). The listing here is left as measured then, per RULES/06; the current block, with its probe, is
  `2026-12-11-the-picture-judges-ffmpeg-cannot-overwrite-the-file-it-names.md`. Source: the judge's item on head
  `1aad367d5`.
