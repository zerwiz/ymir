// pi-watch-keeper.test.mjs — a wake in the helm's queue reaches the live pi session within one cycle.
//
// Loads the real .pi/extensions/gna-pi-watch.ts beside stubbed pi libraries, with a stand-in arm
// client that carries the delivery slot exactly as bin/pi/syn-watch-arm.sh does (print the line, exit).
// Nothing here reads the operator's home, lock or herdr.
//
// Run: bun .agents/tests/pi-watch-keeper.test.mjs   (the extension is read from git, so a worktree
// that leaves .pi/extensions out of its checkout is tested too)
import { execFileSync, spawn, spawnSync } from "node:child_process";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const repo = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

if (!process.versions.bun) {
  const bun = spawnSync("bun", [fileURLToPath(import.meta.url)], { stdio: "inherit" });
  if (bun.error) {
    console.log("skip - no bun here to run the TypeScript extension");
    process.exit(0);
  }
  process.exit(bun.status ?? 1);
}

const work = mkdtempSync(join(tmpdir(), "pi-watch-keeper-"));
const ext = join(work, "ext");
const state = join(work, "state");
const root = join(work, "root");
for (const d of [join(ext, "lib"), state, join(root, "bin", "pi"), join(root, "bin", "agents"), join(root, "bin", "time")]) {
  mkdirSync(d, { recursive: true });
}

const source = (path) => {
  const onDisk = join(repo, path);
  return existsSync(onDisk) ? readFileSync(onDisk, "utf8") : execFileSync("git", ["-C", repo, "show", `HEAD:${path}`], { encoding: "utf8" });
};
writeFileSync(join(ext, "gna-pi-watch.ts"), source(".pi/extensions/gna-pi-watch.ts"));
const stub = (name, body) => writeFileSync(join(ext, "lib", name), body);
stub("skuld-branch-dispatch.ts", 'export const SKULD_BRANCH_DISPATCH_EVENT = "x"; export const createSkuldDispatchOffer = () => ({ accepted: false }); export const scopeForSkuldWake = () => ({ eligible: false, projects: [] });\n');
stub("ro-visibility.ts", 'export const RO_PRESENTATION_EVENT = "y"; export const roTranscriptClassIsVisible = () => true;\n');
stub("rodd-operational-input.ts", "export const encodeRoddOperationalInput = (_kind, text) => text;\n");
stub("ymir-home.ts", "export const resolveYmirRoot = () => process.env.BROKK_ROOT_OVERRIDE;\n");
const lib = (name, body) => {
  const dir = join(work, "node_modules", ...name.split("/"));
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "package.json"), JSON.stringify({ name, type: "module", exports: "./index.js" }));
  writeFileSync(join(dir, "index.js"), body);
};
lib("@earendil-works/pi-tui", "export class Box {} export class Container {} export class Text {}\n");
lib("typebox", "export const Type = { Object: () => ({}) };\n");

const arm = join(root, "bin", "pi", "syn-watch-arm.sh");
writeFileSync(arm, `#!/usr/bin/env bash
echo x >>"$KEEPER_TEST_STATE/starts"
[ -n "\${BROKK_WATCH_PREDECESSOR_ARM_PID:-}" ] && echo "$BROKK_WATCH_PREDECESSOR_ARM_PID" >>"$KEEPER_TEST_STATE/successors"
echo "watcher: started pid=$$ recovery-generation=t.$$"
while :; do
  if [ -s "$KEEPER_TEST_STATE/.arm.event" ]; then
    line="$(head -n1 "$KEEPER_TEST_STATE/.arm.event")"; rm -f "$KEEPER_TEST_STATE/.arm.event"
    printf '%s\\n' "$line"; exit 0
  fi
  [ "\${1-}" = "--handling-delivered" ] && exit 0
  sleep 0.1
done
`);
chmodSync(arm, 0o755);
for (const [file, body] of [["agents/eindri-handoff.sh", ""], ["time/saga-session-start.sh", ""], ["time/saga-wake-drain.sh", 'cat "$KEEPER_TEST_STATE/.classes" 2>/dev/null || echo voice=0 ask=0 report=1']]) {
  writeFileSync(join(root, "bin", file), `#!/usr/bin/env bash\n${body}\n`);
}

// HOME is scratch too: the extension spawns its client through a LOGIN shell, and a seat whose profile
// exports BROKK_STATE_OVERRIDE would otherwise swap in the real state and the real arm client.
Object.assign(process.env, {
  HOME: work,
  YMIR_HOME: work, BROKK_HOME: root, BROKK_ROOT_OVERRIDE: root, BROKK_STATE_OVERRIDE: state,
  BROKK_MACHINE_STATE_DIR: join(work, "machine"), KEEPER_TEST_STATE: state,
  BROKK_PI_ARM_KEEP_MS: "200", BROKK_PI_ARM_KEEP_BACKOFF_MS: "200",
  HERDR_PANE_ID: "w9:p9",
});
// A state override is a seat home, whose lock is `<state>/.lock` — the scratch one, wherever the temp
// directory is. The machine's own primary lock sits beside it under BROKK_MACHINE_STATE_DIR.
const machineLock = join(state, ".lock");
const primaryLock = join(work, "machine", "brokk.lock");
writeFileSync(join(state, ".lock-path"), `${machineLock}\n`);

let failed = 0;
const check = (cond, name) => {
  console.log(`${cond ? "ok" : "not ok"} - ${name}`);
  if (!cond) failed = 1;
};
const until = async (cond, ms = 4000) => {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    if (cond()) return true;
    await new Promise((r) => setTimeout(r, 50));
  }
  return cond();
};
const successors = () => (existsSync(join(state, "successors")) ? readFileSync(join(state, "successors"), "utf8").trim().split("\n").length : 0);
const starts = () => (existsSync(join(state, "starts")) ? readFileSync(join(state, "starts"), "utf8").trim().split("\n").length : 0);

const handlers = {};
const sent = [];
const delivered = [];
const pi = {
  on: (name, fn) => { handlers[name] = fn; },
  events: { on() {}, emit() {} },
  registerCommand() {}, registerTool() {}, registerMessageRenderer() {},
  sendUserMessage: async (content, options) => { sent.push(content); delivered.push({ content, as: options?.deliverAs }); },
};
const { default: extension } = await import(pathToFileURL(join(ext, "gna-pi-watch.ts")).href);
extension(pi);

// Another session: a live process that is NOT an ancestor of this one (an ancestor reads as "ours").
const other = spawn("sleep", ["60"], { stdio: "ignore" });
mkdirSync(join(work, "seat"), { recursive: true });
writeFileSync(join(work, "seat", "lock-hold.sh"), "read -r -t 60 _ <>\"$1\"\n");
spawnSync("mkfifo", [join(work, "hold")]);
const standIn = spawn("bash", [join(work, "seat", "lock-hold.sh"), join(work, "hold")], { stdio: "ignore" });
try {
  // A session that is not the helm: another live process holds the lock with a live supervisor.
  writeFileSync(machineLock, `${other.pid}\n`);
  writeFileSync(`${machineLock}.child`, `${other.pid}\n`);
  handlers.session_start({}, {});
  await new Promise((r) => setTimeout(r, 700));
  check(starts() === 0, "a session beside a live helm starts no arm client");

  // A WORKER IS NOT THE HELM (features council, 2026-12-11). This is a seat home (BROKK_STATE_OVERRIDE
  // names one), and session start seats the session on its OWN seat lock: the keeper sees "owned" and
  // must still start nothing, or every pi worker gets an arm client and a detached watch daemon.
  rmSync(`${machineLock}.child`, { force: true });
  writeFileSync(machineLock, `${process.pid}\n`);
  await new Promise((r) => setTimeout(r, 900));
  check(readFileSync(machineLock, "utf8").trim() === String(process.pid), "the worker really owns its seat lock");
  check(starts() === 0, "a worker session that owns its seat lock starts no arm client");

  // The machine's PRIMARY helm (no seat marker, the machine's own lock): the keeper arms it, with no
  // tool call, because holding the primary lock is being the helm.
  delete process.env.BROKK_STATE_OVERRIDE;
  let lockPath = primaryLock;
  mkdirSync(dirname(primaryLock), { recursive: true });
  writeFileSync(primaryLock, `${process.pid}\n`);
  writeFileSync(join(state, ".lock-path"), `${primaryLock}\n`);
  check(await until(() => starts() === 1), "the session that owns the machine's primary lock is armed within one cycle, by itself");
  check(existsSync(join(state, ".pi-helm-pane")), "the helm's pane is remembered");

  // The wake: the arm fills its slot, and the line is in the session's turn.
  writeFileSync(join(state, ".arm.event"), "signal: wake queue\n");
  check(await until(() => sent.some((m) => m.includes("BROKK WATCHER WAKE") && m.includes("signal: wake queue"))), "a raised wake reaches the pi session");
  check(delivered.find((d) => d.content.includes("signal: wake queue"))?.as === "followUp", "a report-only wake waits for the turn boundary");
  check(await until(() => starts() >= 2), "a successor client stands after the wake");

  // PLAN 344: a CRITICAL alarm is not a note. It lands after the current tool calls, not after the turn.
  writeFileSync(join(state, ".classes"), "voice=0 ask=0 report=1 critical=1\n");
  writeFileSync(join(state, ".wake-queue"), "2026-11-21T01:00:00Z notify garmr CRITICAL first\n");
  writeFileSync(join(state, ".arm.event"), "signal: alarm one\n");
  check(await until(() => delivered.some((d) => d.content.includes("alarm one") && d.as === "steer")), "a CRITICAL wake is delivered as a steer");
  // Phase 2: the same watcher line with a NEW queue line is a new alarm, never a repeat.
  await until(() => starts() >= 3);
  const before1 = delivered.length;
  writeFileSync(join(state, ".wake-queue"), "2026-11-21T01:00:00Z notify garmr CRITICAL first\n2026-11-21T01:01:00Z notify garmr CRITICAL second\n");
  writeFileSync(join(state, ".arm.event"), "signal: alarm one\n");
  check(await until(() => delivered.length > before1), "a second alarm a minute later is not swallowed by the repeat floor");
  rmSync(join(state, ".classes"), { force: true });
  check(await until(() => successors() >= 1), "an ordinary seat spawns its successor with the predecessor named");

  // A seat armed by a systemd service: the lease says mode=systemd with a live pid, and this session
  // owns the lock. The continuity path attaches to that arm and spawns no successor beside it.
  const sysBefore = successors();
  writeFileSync(join(state, ".arm.lease"), `pid=${other.pid} starttime=1 gen=1 mode=systemd role=counsellor state=${state}\n`);
  writeFileSync(join(state, ".arm.event"), "signal: second wake\n");
  check(await until(() => sent.some((m) => m.includes("second wake"))), "the wake is still delivered on a systemd-armed seat");
  await new Promise((r) => setTimeout(r, 700));
  check(successors() === sysBefore, "a systemd-armed seat that owns the lock spawns no successor");
  check(!sent.some((m) => m.includes("could not verify a ready successor")), "and reports no successor failure");
  rmSync(join(state, ".arm.lease"), { force: true });

  // The session is replaced (/new, reload): its client is gone, and another live session holds the
  // lock without an arm child. The keeper takes nothing from it.
  handlers.session_shutdown();
  await new Promise((r) => setTimeout(r, 300));
  writeFileSync(lockPath, `${other.pid}\n`);
  rmSync(`${lockPath}.child`, { force: true });
  let before = starts();
  handlers.session_start({}, {});
  await new Promise((r) => setTimeout(r, 900));
  check(starts() === before && readFileSync(lockPath, "utf8").trim() === String(other.pid), "a live session with no arm child keeps its lock");

  // The seat-lock stand-in holds it (no session does): the helm takes it back and arms by itself.
  before = starts();
  writeFileSync(lockPath, `${standIn.pid}\n`);
  check(await until(() => starts() > before), "the helm arms again over the seat-lock stand-in");
  check(readFileSync(lockPath, "utf8").trim() === String(process.pid), "and holds the lock itself");
} finally {
  handlers.session_shutdown?.();
  other.kill();
  standIn.kill();
  rmSync(work, { recursive: true, force: true });
}
console.log(failed ? "pi-watch-keeper: FAILED" : "pi-watch-keeper: all passed");
process.exit(failed);
