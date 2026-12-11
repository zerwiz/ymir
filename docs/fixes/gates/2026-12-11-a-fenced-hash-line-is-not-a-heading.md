# A fenced `#` line is not a heading to the claims check

**Date:** 2026-12-11 · **Component:** gates (pull request 1049, the judge's item on head `d58c749e6`)

## What was wrong

`bin/gates/checks/readme-claims.py` stops checking inside a CHANGE LOG section, and it found headings with a plain `#`
match. A `# changelog` comment inside a fenced code block opened such a section, so every path named below it on the
page went unchecked: a way past the gate.

## The fix

The reader tracks fences (three or more backticks or tildes, closed by the same mark at least as long). Inside a fence,
and on the fence lines themselves, no line is a heading. Paths inside a fence are still read as claims.

## Proof

```
python3 bin/gates/tests/test_readme_claims.py     # 10 passed; the fenced case fails on the old reader
bash bin/gates/checks/readme-claims.sh --catalogue  # every claim resolves
```

## CHANGE LOG

- **2026-12-11** — forseti (the heart's PR loop), for pull request 1049. Source: the judge's verdict on `d58c749e6`;
  the rework errand `rework-1049-28e70b5` died with the pane server (systemd-oomd, 20:36).
- **2026-12-11** — forseti, rework after the judge's item on `0521cf460`: the row added with the fix put the fence
  *before* the CHANGE LOG, so it passed on the old reader and guarded nothing. Added
  `test_a_fence_inside_the_change_log_does_not_close_it` — a fenced `#` line inside the log, an entry naming a moved
  path below it, exit 0 — which fails on `d58c749e6` (checked 1, missing 1) and passes here; 11 rows now. Source: the
  rework errand `rework-1049-0521cf4`, item 1.
