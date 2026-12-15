// pi-watch-pin-successor.test.mjs — the watcher's successor is the PIN's client, not the session's origin
// release (plan 435 item 2; P-0068). A long-lived pi session kept spawning successors from the release it
// started on after `~/ymir-runtime` had moved.
//
// Run: bun .agents/tests/pi-watch-pin-successor.test.mjs
import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const repo = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const work = mkdtempSync(join(tmpdir(), "pi-watch-pin-"));
const old = join(work, "releases", "aaaaaaaaaaaa");
const now = join(work, "releases", "bbbbbbbbbbbb");
const ext = join(work, "ext");
for (const d of [join(old, "bin", "pi"), join(now, "bin", "pi"), join(ext, "lib")]) mkdirSync(d, { recursive: true });
symlinkSync(now, join(work, "ymir-runtime"));
for (const [name, body] of [
  ["@earendil-works/pi-tui", "export class Box {} export class Container {} export class Text {}\n"],
  ["typebox", "export const Type = { Object: () => ({}) };\n"],
  ["@earendil-works/pi-coding-agent", "export const x = 1;\n"],
]) {
  const dir = join(work, "node_modules", ...name.split("/"));
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "package.json"), JSON.stringify({ name, type: "module", exports: "./index.js" }));
  writeFileSync(join(dir, "index.js"), body);
}
writeFileSync(join(ext, "lib", "skuld-branch-dispatch.ts"), 'export const SKULD_BRANCH_DISPATCH_EVENT = "x"; export const createSkuldDispatchOffer = () => ({ accepted: false }); export const scopeForSkuldWake = () => ({ eligible: false, projects: [] });\n');
writeFileSync(join(ext, "lib", "ro-visibility.ts"), 'export const RO_PRESENTATION_EVENT = "y"; export const roTranscriptClassIsVisible = () => true;\n');
writeFileSync(join(ext, "lib", "rodd-operational-input.ts"), "export const encodeRoddOperationalInput = (_kind, text) => text;\n");
writeFileSync(join(ext, "lib", "ymir-home.ts"), "export const resolveYmirRoot = () => process.env.YMIR_ROOT;\n");
writeFileSync(join(ext, "gna-pi-watch.ts"), (await import("node:fs")).readFileSync(join(repo, ".pi", "extensions", "gna-pi-watch.ts"), "utf8"));

Object.assign(process.env, {
  HOME: work,
  YMIR_HOME: join(work, "home"),
  YMIR_ROOT: old,
  YMIR_RUNTIME_DIR: join(work, "ymir-runtime"),
  BROKK_ROOT_OVERRIDE: old,
  BROKK_HOME: join(work, "home"),
  BROKK_STATE_OVERRIDE: join(work, "state"),
});

let failed = 0;
const check = (cond, name) => {
  console.log(`${cond ? "ok" : "not ok"} - ${name}`);
  if (!cond) failed = 1;
};
try {
  const mod = await import(pathToFileURL(join(ext, "gna-pi-watch.ts")).href);
  const chosen = mod.pinRootFor(old);
  check(chosen === now, `a successor takes the pin (${chosen})`);
  check(chosen !== old, "the origin release is not the successor's root");
} finally {
  rmSync(work, { recursive: true, force: true });
}
process.exit(failed);
