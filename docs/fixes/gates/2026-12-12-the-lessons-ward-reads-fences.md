# The lessons ward reads code fences

**Date:** 2026-12-12 · **Component:** gates

## What was wrong

`lessons-guard.sh` refused a fix note that quotes a page in a four-backtick fence
(`docs/fixes/gate/unversioned-2026-12-11-the-fence-row-guarded-nothing.md`, now on `main`). It found the first
`## CHANGE LOG` line even inside a fence, and its fence tracker flipped on any ``` line, so a three-backtick line inside a
four-backtick fence closed it. Every real section after the quote was then called "after the CHANGE LOG". The same
class the claims reader had (pull request 1049).

## The fix

One fence tracker: a fence opens on three or more backticks or tildes and closes only on the same mark at least as long.
Fenced lines are never headings, and the CHANGE LOG is the first one outside a fence.

## Proof

```
bash bin/gates/tests/test_lessons_guard.sh   # all pass; the fenced case fails on the old ward
bash bin/gates/guards/lessons-guard.sh --base origin/main~1 --head origin/main   # no fold refusal
```

## CHANGE LOG

- **2026-12-12** — forseti (the heart's PR loop), at the operator's word: "Fix all issues."
