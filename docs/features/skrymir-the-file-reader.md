# Skrymir — reading a file in the Files gate

## What it is

The Files gate (Skrymir) shows the home as a tree on the left and the chosen file on the right. The gate fills
the screen and does not scroll as a page: the tree scrolls in its own column and the file in its own, so reading
a long file never moves the tree.

## How a file is shown

- **Markdown** (`.md`, `.markdown`) is shown rendered, as before.
- **JSON** (`.json`) is re-indented with two spaces and shown with line numbers. Numbers are kept exactly as
  written. A file that does not parse says "not valid JSON — shown as written" and shows the text as it is.
- **JSON Lines** (`.jsonl`, `.ndjson`) shows one numbered record per line, each record indented. A line that is
  not JSON is shown as written and counted in one notice.
- **Everything else** (YAML, logs, scripts, env files) is shown with line numbers, tabs expanded to four columns.
- Long lines never wrap: the file scrolls sideways and the line numbers stay in place. The numbers are not part
  of a selection, so a copied block is only the text.
- A very large file (over 2 MB, or over 20,000 lines) shows its first 5,000 lines with a notice. The gate API
  itself does not send a file over 512 KB.

## On a phone

Below 780 px wide the tree sits above the file, each in its own scrolling box.

## Where it lives

`apps/hlidskjalf/src/gates/Files.tsx`, `apps/hlidskjalf/src/components/CodeView.tsx`,
`apps/hlidskjalf/src/components/codeText.ts` (tested in `apps/hlidskjalf/tests/code-text.test.ts`).

## CHANGE LOG

- 2026-12-09 — the worker of errand `hlidskjalf-file-pane-json`: the page written with the fixed scroll and the
  numbered viewer. Fix note: `docs/fixes/hlidskjalf/2026-12-09-skrymir-scrolls-the-file-not-the-page.md`.
