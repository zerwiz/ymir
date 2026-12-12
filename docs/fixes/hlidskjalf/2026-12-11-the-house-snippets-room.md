# The House gate's Snippets room: saved prompts, shared per Gimlé place

**Component:** hlidskjalf · the House gate

## What was missing

Plan 259 §15.8: *"Snippets, shared with the team"* stood as **missing**. A prompt used again and again lived in
a chat history or a scratch file, and nothing tied it to the place (the Gimlé workspace and project) whose team
should have it.

## What changed

- **The Snippets room** (`server/house/rooms/60-snippets.ts`, `src/gates/house/Snippets.tsx`): one Markdown file
  per snippet in the home, `hodd/snippets/<place folder>/<slug>.md`, front matter plus the prompt. The places are
  read from the home's project registry (`place:` of the form `<workspace>/<project>`; a board URL or another
  tool's board is not a place), plus *mine*. Save, edit (a snippet keeps its place), copy, retire and restore —
  retiring is a `retired: true` line, never a deletion. Every change ships through `bin/vault/home-sync.sh` with
  the one named file.
- Names are plain letters: Old Norse letters that do not decompose are mapped (ð→d, þ→th, æ→ae, o with a stroke→o), so
  `Óðrerir` is `odrerir`, not `o-rerir`.
- House cloth: a `select` in a House field is a 44 px target like the rest.

## Proof

- `bun test server/house/ tests/house-cloth.test.ts`: 55 pass — the Snippets tests: places from a registry (a
  board URL and a quoted board name left out), safe folder and file names, a round trip with quotes, save → read →
  edit → retire → restore with the file kept, two snippets with one title get two files, a place outside the
  registry and a path trick refused.
- `npx tsc --noEmit`: clean.
- In a real browser over DevTools:
  - **Real data, read-only:** 17 Gimlé places from the registry plus *mine*, no snippets yet; 1440 and 390,
    nothing overflows at 390; accessibility pass: 32 controls, none unnamed, none under 44 px, 42 text elements,
    none under AA.
  - **On a fixture home with its own bare remote:** saved *Review a pull request* for `whynotproductions/Ymir`,
    retired it, showed the retired ones and restored it; the fixture remote received three commits — *add …*,
    *retire …*, *restore …* — each of the one file.
- Found by the proof and fixed: a Trello board named in the registry showed as a place; `ð` became a dash; the
  place selector was 38 px.

## Not done

- No snippet was written to the operator's home; the first one is his.
- No proof from a release on a second machine (the fleet roads are down).

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 6): written with the change.
