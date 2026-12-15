// pi-watch-successor.test.mjs — a slow successor raises no FAILED line, and there is exactly one arm.
//
// Loads the real .pi/extensions/gna-pi-watch.ts, and in the first case the real bin/pi/syn-watch-arm.sh
// with slow sweeps beside it. Everything lives in a scratch directory; no real helm, lock or home is read.
//
// Run: bun .agents/tests/pi-watch-successor.test.mjs      (LOAD=16 adds that many busy loops meanwhile)
import { execFileSync, spawn, spawnSync } from "node:child_process";
import { chmodSync, cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const self = fileURLToPath(import.meta.url);
const repo = join(dirname(self), "..", "..");

// The client takes the helm only for a harness, so the test runs as a process named `pi`.
if (!process.env.SUCCESSOR_TEST_AS_PI) {
  const bun = spawnSync("bash", ["-c", "command -v bun"], { encoding: "utf8" }).stdout.trim();
  if (!bun || !existsSync("/proc/self/comm")) {
    console.log("skip - needs bun and /proc");
    process.exit(0);
  }
  const bin = mkdtempSync(join(tmpdir(), "pi-as-"));
  symlinkSync(bun, join(bin, "pi"));
  const run = spawnSync(join(bin, "pi"), [self], { stdio: "inherit", env: { ...process.env, SUCCESSOR_TEST_AS_PI: "1" } });
  rmSync(bin, { recursive: true, force: true });
  process.exit(run.status ?? 1);
}

const work = mkdtempSync(join(tmpdir(), "pi-watch-successor-"));
const source = (path) => {
  const onDisk = join(repo, path);
  return existsSync(onDisk) ? readFileSync(onDisk, "utf8") : execFileSync("git", ["-C", repo, "show", `HEAD:${path}`], { encoding: "utf8" });
};
const put = (path, body) => {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, body);
  chmodSync(path, 0o755);
};

const ext = join(work, "ext");
const state = join(work, "state");
const root = join(work, "root");
mkdirSync(state, { recursive: true });
put(join(ext, "gna-pi-watch.ts"), source(".pi/extensions/gna-pi-watch.ts"));
put(join(ext, "lib", "skuld-branch-dispatch.ts"), 'export const SKULD_BRANCH_DISPATCH_EVENT = "x"; export const createSkuldDispatchOffer = () => ({ accepted: false }); export const scopeForSkuldWake = () => ({ eligible: false, projects: [] });\n');
put(join(ext, "lib", "ro-visibility.ts"), 'export const RO_PRESENTATION_EVENT = "y"; export const roTranscriptClassIsVisible = () => true;\n');
put(join(ext, "lib", "rodd-operational-input.ts"), "export const encodeRoddOperationalInput = (_kind, text) => text;\n");
put(join(ext, "lib", "ymir-home.ts"), "export const resolveYmirRoot = () => process.env.BROKK_ROOT_OVERRIDE;\n");
for (const [name, body] of [
  ["@earendil-works/pi-tui", "export class Box {} export class Container {} export class Text {}\n"],
  ["typebox", "export const Type = { Object: () => ({}) };\n"],
]) {
  put(join(work, "node_modules", name, "package.json"), JSON.stringify({ name, type: "module", exports: "./index.js" }));
  put(join(work, "node_modules", name, "index.js"), body);
}
const arm = join(root, "bin", "pi", "syn-watch-arm.sh");
// The whole bin, so the client's own libraries are the real ones; the sweeps, the daemon door and the
// identity check are replaced below.
cpSync(join(repo, "bin"), join(root, "bin"), { recursive: true });
rmSync(join(root, "bin", "seat", "helm-identity.sh"), { force: true });
// The lock is the engine's state module, found from a tree that has RULES/ and .pi/.
cpSync(join(repo, "src", "ymir_runtime"), join(root, "src", "ymir_runtime"), { recursive: true });
for (const d of ["RULES", ".pi"]) mkdirSync(join(root, d), { recursive: true });
// After the copy, so no real time door runs here.
put(join(root, "bin", "time", "saga-session-start.sh"), "#!/usr/bin/env bash\n");
put(join(root, "bin", "time", "saga-wake-drain.sh"), "#!/usr/bin/env bash\necho voice=0 ask=0 report=1\n");

// The stand-in client. `mode` names how the next SUCCESSOR behaves; a first arm is always prompt.
// Like the real one it leaves a `sleep` holding its pipes when it is killed.
const standIn = `#!/usr/bin/env bash
[ "\${1-}" = --handling-delivered ] && { echo "$2" >>"$T_STATE/handled"; exit 0; }
mode=prompt
[ -n "\${BROKK_WATCH_PREDECESSOR_ARM_PID:-}" ] && mode="$(cat "$T_STATE/mode")"
echo $$ >>"$T_STATE/pids"
case "$mode" in
  slow) sleep 3 ;;
  hung) sleep 20 ;;
  deaf) trap '' TERM; while :; do sleep 1; done ;;
esac
echo "watcher: started pid=$$ recovery-generation=t.$$"
while :; do
  if [ -s "$T_STATE/.arm.event" ]; then
    line="$(head -n1 "$T_STATE/.arm.event")"; rm -f "$T_STATE/.arm.event"
    printf '%s\\n' "$line"; exit 0
  fi
  sleep 0.2
done
`;

delete process.env.YMIR_RUNTIME_DIR;
// YMIR_ROOT is set because os.homedir() keeps the real home: without it the extension finds the PIN and runs
// its real session start.
Object.assign(process.env, {
  HOME: work, YMIR_HOME: work, YMIR_ROOT: root, YMIR_STATE_DIR: state, BROKK_HOME: root, BROKK_ROOT_OVERRIDE: root, BROKK_STATE_OVERRIDE: state,
  BROKK_MACHINE_STATE_DIR: join(work, "machine"), T_STATE: state, YMIR_ARM_TREE: "1",
  BROKK_WATCH_POLL_SECONDS: "3", BROKK_PI_ARM_KEEP_MS: "500",
  BROKK_PI_ARM_READY_TIMEOUT_MS: "1500", BROKK_PI_ARM_SLOW_TIMEOUT_MS: "6000",
  BROKK_WATCH_ARM_RETIRE_TIMEOUT_MS: "1000", BROKK_WATCH_REARM_RETRY_BASE_MS: "50",
});
writeFileSync(join(state, ".lock"), `${process.pid}\n`);
writeFileSync(join(state, ".lock-path"), `${join(state, ".lock")}\n`);

let failed = 0;
const check = (cond, name) => {
  console.log(`${cond ? "ok" : "not ok"} - ${name}`);
  if (!cond) failed = 1;
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (cond, ms) => {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    if (cond()) return true;
    await sleep(50);
  }
  return cond();
};
// Live arm clients of THIS scratch root: the script itself, not its command-substitution forks.
const arms = () => {
  const rows = spawnSync("ps", ["-eo", "pid=,ppid=,args="], { encoding: "utf8" }).stdout.split("\n")
    .map((r) => r.trim().match(/^(\d+)\s+(\d+)\s+(.*)$/)).filter(Boolean);
  const mine = rows.filter((r) => r[3].includes(arm) && r[3].endsWith("--restart"));
  const pids = new Set(mine.map((r) => r[1]));
  return mine.filter((r) => !pids.has(r[2])).map((r) => r[1]);
};

const handlers = {};
let command = null;
const sent = [];
const pi = {
  on: (name, fn) => { handlers[name] = fn; },
  events: { on() {}, emit() {} },
  registerCommand(_name, options) { command = options.handler; },
  registerTool() {}, registerMessageRenderer() {},
  sendUserMessage: async (content) => { sent.push(content); },
};
const failures = () => sent.filter((m) => m.includes("watcher: FAILED"));
const wake = async (name) => {
  writeFileSync(join(state, ".arm.event"), `signal: ${name}\n`);
  return until(() => sent.some((m) => m.includes(`signal: ${name}`)), 30000);
};

const burners = Array.from({ length: Number(process.env.LOAD || 0) }, () => spawn("bash", ["-c", "while :; do :; done"], { stdio: "ignore" }));
const { default: extension } = await import(pathToFileURL(join(ext, "gna-pi-watch.ts")).href);
extension(pi);
const start = () => command("", { ui: { notify() {} } });
const stop = async () => {
  handlers.session_shutdown?.();
  await until(() => arms().length === 0, 5000);
  sent.length = 0;
};
try {
  // 1 — the REAL client, its sweeps far slower than the ready window.
  put(arm, source("bin/pi/syn-watch-arm.sh"));
  put(join(root, "bin", "pi", "syn-watch.sh"), `#!/usr/bin/env bash\n[ "$1" = start ] && printf 'pid=%s gen=1 mode=daemon state=%s\\n' ${process.pid} "$T_STATE" >"$T_STATE/.arm.lease"\n`);
  put(join(root, "bin", "agents", "eindri-handoff.sh"), "#!/usr/bin/env bash\n");
  put(join(root, "bin", "seat", "seat-reap.sh"), "#!/usr/bin/env bash\necho x >>\"$T_STATE/sweeps\"\nexit 0\n");
  handlers.session_start({}, {});
  await start();
  check(await until(() => existsSync(join(state, ".arm.lease")) && arms().length === 1, 10000), "real client: armed");
  put(join(root, "bin", "seat", "seat-reap.sh"), "#!/usr/bin/env bash\necho x >>\"$T_STATE/sweeps\"\nsleep 8\necho 'swept one seat'\n");
  const first = arms()[0];
  check(await wake("real"), "real client: the wake is delivered");
  await sleep(2500);
  check(failures().length === 0, "real client: a slow sweep raises no FAILED line");
  check(arms().length === 1 && arms()[0] !== first, "real client: exactly one arm, the successor");
  const next = arms()[0];
  check(await wake("real-again"), "real client: the successor carries the next wake while its sweep may still run");
  await sleep(2500);
  check(arms().length === 1 && arms()[0] !== next && failures().length === 0, "real client: still one arm, still no FAILED");
  // the first arm's own sweep, then ONE for the successors while it still runs
  check(readFileSync(join(state, "sweeps"), "utf8").trim().split("\n").length === 2, "real client: one sweep at a time");
  check(await until(() => existsSync(join(state, ".arm.sweep")) && readFileSync(join(state, ".arm.sweep"), "utf8").includes("swept one seat"), 15000), "real client: the sweep still ran, its words kept");
  await stop();

  // 2 — a successor slower than the ready window.
  put(arm, standIn);
  writeFileSync(join(state, "mode"), "slow\n");
  handlers.session_start({}, {});
  await start();
  await until(() => arms().length === 1, 5000);
  let began = Date.now();
  check(await wake("slow"), "slow successor: the wake is delivered");
  check(Date.now() - began < 2800, "slow successor: without waiting for it to be ready");
  check(await until(() => existsSync(join(state, "handled")), 6000), "slow successor: handling is confirmed once it is ready");
  await sleep(1000);
  check(failures().length === 0, "slow successor: no FAILED line");
  check(arms().length === 1, "slow successor: exactly one arm");
  check(await wake("slow-next"), "slow successor: it carries the next wake");
  await sleep(4500);
  check(arms().length === 1 && failures().length === 0, "slow successor: one arm after it, no FAILED");
  await stop();

  // 3 — a successor that never speaks, and one that also ignores SIGTERM.
  for (const mode of ["hung", "deaf"]) {
    writeFileSync(join(state, "mode"), `${mode}\n`);
    handlers.session_start({}, {});
    await start();
    await until(() => arms().length === 1, 5000);
    check(await wake(mode), `${mode} successor: the wake is delivered`);
    const stuck = arms()[0];
    writeFileSync(join(state, "mode"), "prompt\n");
    check(await until(() => arms().length === 1 && arms()[0] !== stuck, 15000), `${mode} successor: retired and replaced by one arm`);
    await sleep(500);
    check(arms().length === 1, `${mode} successor: never two arms left standing`);
    check(await until(() => failures().length > 0, 3000), `${mode} successor: a real hang is still reported`);
    check(!sent.some((m) => m.includes("did not exit")), `${mode} successor: a dead client is seen as exited though its sleep lives on`);
    await stop();
  }
} finally {
  handlers.session_shutdown?.();
  for (const b of burners) b.kill("SIGKILL");
  for (const p of arms()) process.kill(Number(p), "SIGKILL");
  await sleep(300);
  rmSync(work, { recursive: true, force: true });
}
console.log(failed ? "pi-watch-successor: FAILED" : "pi-watch-successor: all passed");
process.exit(failed);
