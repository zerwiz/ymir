# Skrymir scrolls the file, not the page, and shows files as numbered lines

**Component:** hlidskjalf · the Files gate (Skrymir)

## What the operator saw

Reading a 17 KB markdown rule in the Files gate, the whole page scrolled and the file tree moved with it.
A `.json` file was shown wrapped, without its indentation lines lining up and without line numbers; a `.jsonl`
ledger was one unreadable wall. His word (2026-12-09): "i need to scroll the md file but not the file tree. and
the views cant show jsons with number rows".

## The cause

- **The scroll belonged to the stage.** `.stage` is the hall's one scroll box. The Files layout had no height of
  its own (`min-height: 420px`, no `min-height: 0` down the chain), so the tree grew to its full length and the
  stage scrolled. The preview carried a fixed `max-height: 520px`. Measured on main at 1280×720 with
  `RULES/ai-models.md` open: the stage scrolled 1043 px in a 472 px box, the tree was 816/816 px (it never scrolled
  by itself), the preview was 6121/520 px.
- **Everything that was not markdown was one text node** in a `white-space: pre-wrap; word-break: break-word` box
  (`Files.tsx` line 253: `{isMarkdown ? <Markdown/> : body}`).

## What changed

- `src/app/Shell.tsx`: the stage carries `data-gate`. `shell.css`: on `.stage[data-gate='files']` the stage is a
  flex column its content fills.
- `components.css`: `.files-gate` and `.files-layout` fill what is left (`flex: 1; min-height: 0`), the grid row is
  `minmax(0, 1fr)`, each `.files-pane` is `min-height: 0; overflow: hidden`, and `.file-tree` and `.file-preview`
  each scroll their own column (`overflow: auto; overscroll-behavior: contain`). The `max-height: 520px` is gone. A
  240 px floor keeps a very short window usable: below it the stage scrolls rather than crush a pane.
- `mobile.css` (≤780 px): the tree sits above the file (1 : 2 of the height), each scrolling its own box.
- New `src/components/codeText.ts` (pure, no React): `kindOf`, `splitLines`, `expandTabs` (4-column stops),
  `prettyJson` (re-indents with 2 spaces **without** `JSON.parse` round-tripping the values, so
  `12345678901234567890` and `1.50` stay as written), `guard` (over 2 MB or 20,000 lines: a notice and the first
  5,000 lines), and `formatCode` (JSON pretty or one quiet "not valid JSON — shown as written" line and the raw
  text; JSONL one numbered record per source line, continuation lines unnumbered; anything else numbered as is).
- New `src/components/CodeView.tsx`: two `<pre>` blocks of the same line height, a sticky gutter that is not
  selectable and a text column with `white-space: pre` and horizontal scroll. Two text nodes, not one per line.
- `Files.tsx`: markdown keeps its reader; a file with a body goes to `CodeView`; messages (directory, reading,
  a server note, an error) stay one quiet line. The preview is keyed on the path, so a new file opens at its top.

## Proof

- `bun test tests/code-text.test.ts` in `apps/hlidskjalf`: 18 pass.
- `npx tsc --noEmit` in `apps/hlidskjalf`: clean.
- In a real browser on the dev server (gate API and vite on spare ports), after the change:
  - 1280×720, `RULES/ai-models.md`: stage 472/472 (no page scroll), preview 6121/245 and tree 1744/245 each
    scroll; preview to 3000 left the tree and the stage at 0; tree to 200 left the preview at 3000.
  - `config/model-chain.json`: 37 numbered lines, gutter and text tops aligned to the pixel, 20 px line height in
    both, gutter `user-select: none`, `white-space: pre`, scroll width 2911 px in a 718 px box, gutter at offset 0
    after a horizontal scroll of 800 px.
  - `hodd/data/fleet.json`: 158 pretty lines. `hodd/lessons/ledger.jsonl`: 10 records numbered 1–10, 147 rows.
  - A 2-line file: 2 rows, preview 245/245 (no vertical scrollbar).
  - 390×844: stage 788/788, tree 120 px box above, file 290 px box below, each scrolling alone.

## Not done

- The panel at 1280×720 is 245 px of file: the shell's stream (192 px) and the gate's own title take the rest. The
  stream is resizable; the gate's title and deck are left as they were.
- The server still refuses to preview a file over 512 KB (`fileContent` in `server/index.ts`), so the 2 MB guard
  in the viewer is a second ward; the line guard (20,000) is the one a large log or ledger meets.
- No proof yet from a release on a second machine.

## CHANGE LOG

- 2026-12-09 — the worker of errand `hlidskjalf-file-pane-json`: written with the change.
