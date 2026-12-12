## seat · unversioned · 2026-12-12 — the context-left test loads the extension it proves

### Why
`.agents/tests/context-left.test.sh` was red on main for two reasons. First, it imported `index.ts` with plain `node`, and a node built without type stripping (a distro build) refuses that with `ERR_UNKNOWN_FILE_EXTENSION`. In a Yggdrasil worktree it also found no extension, because `.pi/extensions/` is sparse-excluded there. The test now picks a runtime by loading a real `.ts` file (node, node with `--experimental-strip-types`, then bun) and skips by name when none can. In a sparse worktree it tests the copy in the index. The live-door check also waited for a file the earlier run had already written; it now removes that record and waits for the holder's own.

Second, a real fault in the extension: it published to `<home>/hodd/state/context-left/`, the shelf retired on 2026-11-19, while `bin/seat/context.sh` and the voice read `<home>/state/context-left/`. No reader ever saw a pi seat's reading. The extension now publishes where they read.

Third: a refused reading carried no session and no time, so it was published to a shared `unknown.json` while the session's own file kept the older number. A refusal now names its session and replaces that file.

### Files
- `.agents/tests/context-left.test.sh`
- `.pi/extensions/context-left/index.ts`
- `.pi/extensions/context-left/reading.ts`

## CHANGE LOG

- 2026-12-12 — filed with the errand `wave1-1-17-context-left` (build queue row 1.17, plan 358).
