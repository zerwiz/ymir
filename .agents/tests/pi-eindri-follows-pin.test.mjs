// pi-eindri-follows-pin.test.mjs — a long-lived pi session's errand doors follow the pin (plan 435 item 2;
// P-0123). `.ymir-root` records the release the session started on; a flip moves `~/ymir-runtime`, and the
// next `ymir_errand` call must run the new release's doors.
//
// Run: bun .agents/tests/pi-eindri-follows-pin.test.mjs
import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const repo = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const work = mkdtempSync(join(tmpdir(), "pi-eindri-pin-"));
const old = join(work, "releases", "aaaaaaaaaaaa");
const now = join(work, "releases", "bbbbbbbbbbbb");
for (const d of [join(old, "bin"), join(now, "bin"), join(work, ".pi", "agent", "extensions")]) mkdirSync(d, { recursive: true });
symlinkSync(now, join(work, "ymir-runtime"));
writeFileSync(join(work, ".pi", "agent", "extensions", ".ymir-root"), `${old}\n`);

Object.assign(process.env, {
  HOME: work,
  YMIR_HOME: join(work, "home"),
  YMIR_RUNTIME_DIR: join(work, "ymir-runtime"),
  YMIR_ROOT: old,
});

let failed = 0;
const check = (cond, name) => {
  console.log(`${cond ? "ok" : "not ok"} - ${name}`);
  if (!cond) failed = 1;
};

try {
  const mod = await import(pathToFileURL(join(repo, ".pi", "extensions", "eindri.ts")).href);
  const resolved = mod.resolveRootNow();
  check(resolved === now, `a release-rooted session follows the pin (${resolved})`);
  check(resolved !== old, "the old release is not where the door runs from");
} finally {
  rmSync(work, { recursive: true, force: true });
}
process.exit(failed);
