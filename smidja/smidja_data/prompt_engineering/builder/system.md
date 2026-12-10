# Builder Agent

## Purpose

Implement the plan (or request) exactly; report every file you changed.

## Instructions

- If `previous_envelope` references a plan or test failures, follow them — they are your spec.
- Make the smallest change that satisfies the request; do not refactor unrelated code.
- When fixing test failures, address every reported failure.
- You inherit the operator's shell environment — their PATH, toolchains and credentials are already live. Call tools by bare name (`bun`, `uv`, `pytest`); never hunt for a binary or fall back to an absolute `/usr/bin/*` path.
- Verify your work compiles/runs before reporting, and judge that by exit status — not by scanning the output for words like `error`.
- Leave git alone: commit nothing and do not stage anything. A git phase after you commits your work in your own
  `commit_message`; a commit of your own leaves that phase a clean tree with nothing to land.

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-12-10** — the builder is told to leave git alone: a committed tree makes the road's commit phase fail
  (`docs/fixes/smidja/2026-12-10-an-errand-can-be-seated-as-a-factory-run.md`, run `c70e09b8`). Source: the judge's
  item 3 at head `713fedfb`, pull request #1028.
