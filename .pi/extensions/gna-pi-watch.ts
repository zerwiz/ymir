
// The vault, resolved by the house's own resolver — never `$HOME/Documents/ymirhome`,
// which is this seat's layout and not a rule (Rule 04; 0.1.53 lost a push to that guess,
// and the ward now scans .pi/ so a guess here fails the build).
function resolveRoot(): string {
  const fromEnv = process.env.YMIR_ROOT?.trim();
  if (fromEnv) return fromEnv;
  const pointer = join(homedir(), ".pi", "agent", "extensions", ".ymir-root");
  if (existsSync(pointer)) {
    for (const line of readFileSync(pointer, "utf8").split("\n")) {
      const root = line.trim();
      if (root && existsSync(join(root, "bin"))) return root;
    }
  }
  throw new Error("YMIR_ROOT is not set and ~/.pi/agent/extensions/.ymir-root holds no usable root");
}

function resolveHome(): string {
  const fromEnv = process.env.YMIR_HOME?.trim();
  if (fromEnv) return fromEnv;
  const v = execFileSync("bash", [join(resolveRoot(), "bin", "vault", "hodd.sh"), "path"], {
    encoding: "utf8", stdio: ["ignore", "pipe", "ignore"],
  }).trim();
  if (!v) throw new Error("the vault path is empty — run `bin/vault/hodd.sh path` and read what it says");
  // hodd.sh path answers the HOARD (…/ymirhome/hodd); the state dir this file seated
  // from it (`${ymirHome}/state`) lives at the HOME root, so the base is the hoard's
  // PARENT. Same lesson, same line, as ymirhome.ts:8.
  return dirname(v);
}

// Brokk primary watcher bridge for Pi.
//
// Session-generation ownership (stated once here):
// Pi emits session_shutdown for ordinary same-process replacements (/new, /resume,
// /fork, reload) as well as terminal quit. This extension binds one generation per
// session activation. Only the active live generation may start, stop, rearm, or
// clear the arm child. Replacement session_start (or a fresh smidja bind) activates
// a new live generation so monitoring can arm again without restarting Pi. Terminal
// quit leaves the final generation stopped so late callbacks cannot rearm. Stale
// callbacks from a prior generation are no-ops against the active replacement.
import { execFile, execFileSync, spawn, spawnSync, type ChildProcess } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, isAbsolute, resolve, sep, join } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI, Theme } from "@earendil-works/pi-coding-agent";
import { Box, Container, Text, type Component } from "@earendil-works/pi-tui";
import { Type } from "typebox";
import {
  createSkuldDispatchOffer,
  SKULD_BRANCH_DISPATCH_EVENT,
  scopeForSkuldWake,
} from "./lib/skuld-branch-dispatch.ts";
import {
  type RoPresentationState,
  roTranscriptClassIsVisible,
  RO_PRESENTATION_EVENT,
} from "./lib/ro-visibility.ts";
import { encodeRoddOperationalInput } from "./lib/rodd-operational-input.ts";
import { resolveYmirRoot } from "./lib/ymir-home.ts";

type ArmResult = {
  ok: boolean;
  message: string;
};

type LockOwnership = "owned" | "missing" | "other";

type CloseClassification = {
  kind: "actionable" | "failure";
  message: string;
};

type WatchToolShellState = {
  shell?: Box;
  call?: Component;
  result?: Component;
};

type WatchToolRenderContext = {
  isError: boolean;
  isPartial: boolean;
};

type SessionGeneration = {
  id: number;
  stopping: boolean;
  child: ChildProcess | null;
  retryTimer: ReturnType<typeof setTimeout> | null;
  retryFailures: number;
  restoring: boolean;
  seq: number;
};

function refreshWatchToolShell(
  state: WatchToolShellState,
  theme: Theme,
  context: WatchToolRenderContext,
): Box {
  const background = context.isPartial
    ? (text: string) => theme.bg("toolPendingBg", text)
    : context.isError
      ? (text: string) => theme.bg("toolErrorBg", text)
      : (text: string) => theme.bg("toolSuccessBg", text);
  const shell = state.shell ?? new Box(1, 1, background);
  state.shell = shell;
  shell.setBgFn(background);
  shell.clear();
  if (state.call) shell.addChild(state.call);
  if (state.result) shell.addChild(state.result);
  return shell;
}

const extensionFile = fileURLToPath(import.meta.url);
const extensionDir = dirname(extensionFile);
// The distro root is recorded at deploy time (`.ymir-root`, written by
// bin/seat/valknut-load.sh) and read back here: a deployed copy cannot find its own
// bin/ by walking up from ${HOME}/.pi/agent/extensions. See lib/ymir-home.ts.
const root = resolveYmirRoot(extensionDir);
const fmHome = process.env.BROKK_HOME || process.env.BROKK_ROOT_OVERRIDE || root;
const fmRoot = process.env.BROKK_ROOT_OVERRIDE || root;
// THE SUCCESSOR TAKES THE PIN, NOT THE SESSION'S ORIGIN RELEASE (plan 435 item 2; P-0068). `.ymir-root`
// records the release this session started on. A flip moves `~/ymir-runtime`, but the extension kept
// spawning a successor from the old release, so a long-lived session kept running old code. The pin is
// asked at each spawn: when fmRoot is a release on the pin's shelf, the successor's own root is the pin.
export function pinRootFor(fromRoot: string): string {
  const pin = process.env.YMIR_RUNTIME_DIR?.trim() || join(homedir(), "ymir-runtime");
  try {
    const from = realpathSync(fromRoot);
    const to = realpathSync(pin);
    if (dirname(from) === dirname(to) && basename(dirname(to)) === "releases"
        && existsSync(join(to, "bin"))) return to;
  } catch {
    // a working tree, or no pin: the session's own root stays
  }
  return fromRoot;
}

function supervisorRoot(): string {
  return pinRootFor(fmRoot);
}
// The runtime's records live in the OPERATOR'S HOME (Rule 04), and every shell
// tool resolves that through bin/vault/hoard-lib.sh: $YMIR_HOME -> the recorded choice
// (~/.config/ymir/home) -> $HOME/Documents/ymirhome. The extension MUST resolve
// the same place. It once fell back to `${fmHome}/state` — the CODE TREE — while
// the Eindri handoff (bin/agents/eindri-acclaim.sh) wrote $YMIR_STATE_DIR/.wake-queue in
// the hoard. Two queues: the handoff filled one, this watched the other, and no
// wake ever surfaced (2026-09-23). A seat still overrides via BROKK_STATE_OVERRIDE.
const ymirHome = (() => {
  const env = process.env.YMIR_HOME;
  if (env) return env;
  try {
    const rec = readFileSync(`${process.env.HOME || root}/.config/ymir/home`, "utf8").trim();
    if (rec) return rec;
  } catch {
    // no recorded choice — fall back to the documented default
  }
  return resolveHome();
})();
const state = process.env.BROKK_STATE_OVERRIDE || `${ymirHome}/state`;
const config = process.env.BROKK_CONFIG_OVERRIDE || `${fmHome}/config`;
// plan 257 H6: this is the TREE's client, kept as the fallback; the spawn line below runs
// the PIN's client (bin/pi/arm-pin-lib.sh), and the tree's client hands over to the pin
// itself, so a session's branch is never the code that supervises.
const armScript = `${fmRoot}/bin/pi/syn-watch-arm.sh`;
const marker = `${state}/.pi-watch-extension-loaded`;
const extensionVersion = `sha256:${createHash("sha256").update(readFileSync(extensionFile)).digest("hex")}`;
const retryBaseMs = positiveInteger("BROKK_WATCH_REARM_RETRY_BASE_MS", 250);
const retryMaxMs = positiveInteger("BROKK_WATCH_REARM_RETRY_MAX_MS", 4000);
const retryLimit = positiveInteger("BROKK_WATCH_REARM_RETRY_LIMIT", 5);
// 35s on Windows so the budget stays above arm's MSYS confirm default (30s in
// bin/pi/syn-watch-arm.sh): a slow but successful Git Bash cold start must not be
// SIGTERMed mid-confirmation. Conditioned on win32 so other platforms keep 12s.
const armReadyTimeoutMs = positiveInteger(
  "BROKK_PI_ARM_READY_TIMEOUT_MS",
  process.platform === "win32" ? 35000 : 12000,
);
const armRetireTimeoutMs = positiveInteger("BROKK_WATCH_ARM_RETIRE_TIMEOUT_MS", 1000);
// A successor past the ready window but still running is slow, not failed: it has this long in all.
const armSlowTimeoutMs = positiveInteger("BROKK_PI_ARM_SLOW_TIMEOUT_MS", 120000);
// How long a dead client's pipes are read before they are dropped.
const armDrainMs = 200;
// The keeper: how often a helm session that has no arm child gets one back, and how long it waits
// after the retries were spent before it tries again.
const armKeepMs = positiveInteger("BROKK_PI_ARM_KEEP_MS", 5000);
const armKeepBackoffMs = positiveInteger("BROKK_PI_ARM_KEEP_BACKOFF_MS", 60000);
// The pane that armed last is the helm's. A restarted pi in that pane is the helm again.
const helmPaneFile = `${state}/.pi-helm-pane`;
const repairOnlyHint = "call gna_watch_arm again only after a later notification says the cycle is missing, failed, or unhealthy";
const shuttingDownMessage = "watcher: not armed - Pi session is shutting down";

let nextGenerationId = 0;
let activeGeneration: SessionGeneration | null = null;
const armReadiness = new WeakMap<ChildProcess, Promise<boolean>>();
const armClose = new WeakMap<ChildProcess, Promise<void>>();
const armRecovery = new WeakMap<ChildProcess, { generation: string; watcherPid: string }>();

function positiveInteger(name: string, fallback: number): number {
  const value = Number(process.env[name]);
  if (!Number.isFinite(value) || value <= 0) return fallback;
  return Math.floor(value);
}

function parentPid(pid: string): string {
  const result = spawnSync("ps", ["-o", "ppid=", "-p", pid], { encoding: "utf8" });
  if (result.status !== 0) return "";
  return result.stdout.trim();
}

// Liveness that actually sees death: process.kill(pid, 0) alone "succeeds" for
// a zombie (dead but unreaped) and for a recycled pid. /proc/<pid>/stat resolves
// both — the state character (field 3: Z = zombie, X = dead) and the process
// starttime (field 22), which is stable for a pid's whole life. A mismatch with
// the starttime recorded at acquire means the original holder is gone and the
// kernel handed the pid to an unrelated process.
function procStatParts(pid: string): string[] | null {
  if (!/^[0-9]+$/.test(pid) || pid === "1") return null;
  try {
    const stat = readFileSync(`/proc/${pid}/stat`, "utf8");
    const close = stat.lastIndexOf(")");
    if (close < 0) return null;
    const parts = stat.slice(close + 2).trim().split(/\s+/);
    return parts[0] === "" ? parts.slice(1) : parts;
  } catch {
    return null;
  }
}

function procStarttime(pid: string): string {
  const parts = procStatParts(pid);
  // Field 22 sits at index 19 after the comm field (remaining fields start at 3).
  return parts && parts.length > 19 ? parts[19] : "";
}

function pidAlive(pid: string, starttime = ""): boolean {
  const parts = procStatParts(pid);
  if (parts) {
    if (parts[0] === "Z" || parts[0] === "X") return false;
    if (starttime) {
      const current = parts.length > 19 ? parts[19] : "";
      if (current && current !== starttime) return false;
    }
  }
  try {
    process.kill(Number(pid), 0);
    return true;
  } catch {
    return false;
  }
}

// The machine-global state dir — the primary's lock lives here, never in the
// tree (mirrors gleipnir_machine_state_dir in bin/vault/gleipnir-lock-lib.sh).
function machineStateDir(): string {
  const env = process.env.BROKK_MACHINE_STATE_DIR;
  if (env) return env;
  const xdg = process.env.XDG_STATE_HOME;
  const base = xdg && xdg.trim() ? xdg : `${process.env.HOME || root}/.local/state`;
  return `${base}/ymir`;
}

// A seat (Eindri-home) keeps a per-home lock; the primary's lock is machine-global.
function isSeatHome(): boolean {
  return Boolean(process.env.BROKK_STATE_OVERRIDE) || process.env.BROKK_HOME_KIND === "eindri";
}

// The machine's OWN primary lock — the one a helm session takes. A seat home keeps a per-home lock
// under its own state dir, so holding one is no claim to the helm (features council, 2026-12-11).
function isPrimaryLockPath(): boolean {
  return resolve(resolvedLockPath()) === resolve(machineStateDir(), "brokk.lock");
}

function derivedLockPath(): string {
  return isSeatHome() ? `${state}/.lock` : `${machineStateDir()}/brokk.lock`;
}

// A synced pointer may name another user's home — a box reinstalled under a new
// username (heimdallomarchy -> heimdall) carries the old pointer in $YMIR_HOME,
// which syncs between machines. A path that does not live under the current
// user's home cannot be this machine's lock, so it is stale by definition and
// must never be trusted: it once made the arm mkdir a foreign home and fail with
// EACCES, stranding supervision (2026-09-23).
function pointerIsCurrentMachine(path: string): boolean {
  if (!path || !isAbsolute(path)) return false;
  const home = process.env.HOME || process.env.USERPROFILE || "";
  if (!home) return path === derivedLockPath();
  const prefix = home.endsWith(sep) ? home : `${home}${sep}`;
  return path === home || path.startsWith(prefix);
}

// Rewrite a stale pointer so the next reader (and the shell tools) see the truth.
function healLockPointer(path: string): void {
  try {
    mkdirSync(state, { recursive: true });
    writeFileSync(`${state}/.lock-path`, `${path}\n`);
  } catch {
    // best-effort: a read-only home still resolves correctly below
  }
}

// The resolved session-lock path. The primary holds a machine-global lock; an
// Eindri-home holds a per-home one. gleipnir-lock-lib.sh records whichever it
// resolved in state/.lock-path, but a pointer carried in from another machine is
// validated against the current home before it is trusted; a stale one is healed
// to the path this machine derives.
function resolvedRoot(): string {
  const fromEnv = process.env.YMIR_ROOT?.trim();
  if (fromEnv) return fromEnv;
  const pointer = join(homedir(), ".pi", "agent", "extensions", ".ymir-root");
  if (existsSync(pointer)) {
    for (const line of readFileSync(pointer, "utf8").split("\n")) {
      const root = line.trim();
      if (root && existsSync(join(root, "bin"))) return root;
    }
  }
  return fileURLToPath(new URL("..", import.meta.url));
}

function resolvedLockPath(): string {
  let pointer = "";
  try {
    pointer = readFileSync(`${state}/.lock-path`, "utf8").trim();
  } catch {
    // no pointer yet — pre-machine-lock session
  }
  if (pointer && pointerIsCurrentMachine(pointer)) return pointer;
  const derived = derivedLockPath();
  if (pointer) healLockPointer(derived);
  return derived;
}

// The arm service's lease says who really holds the helm's arm. A seat armed by a systemd
// service (`mode=systemd`, a live pid, this state dir) already has its watcher: a second arm
// cannot be born beside it, so the continuity path attaches to it and spawns nothing.
function systemdArmHeld(): boolean {
  let lease = "";
  try {
    lease = readFileSync(`${state}/.arm.lease`, "utf8");
  } catch {
    return false;
  }
  const field = (key: string): string => lease.match(new RegExp(`(?:^|\\s)${key}=(\\S*)`))?.[1] ?? "";
  if (field("mode") !== "systemd") return false;
  const pid = field("pid");
  if (!/^[0-9]+$/.test(pid) || !pidAlive(pid)) return false;
  return field("state") === "" || field("state") === state;
}

function lockOwnership(): LockOwnership {
  const lockPath = resolvedLockPath();
  let lockPid = "";
  try {
    lockPid = readFileSync(lockPath, "utf8").trim();
  } catch {
    return "missing";
  }
  // An empty lock carries no verifiably-live holder — a vacant helm, not
  // another session's. Classify it missing so the reclaim takes the helm in
  // place; a truncated/empty lock must never strand supervision or punt to a
  // manual session start.
  if (!lockPid) return "missing";
  if (!/^[0-9]+$/.test(lockPid) || lockPid === "1") return "other";
  let pid = String(process.pid);
  for (let i = 0; i < 8; i += 1) {
    if (pid === lockPid) return "owned";
    pid = parentPid(pid);
    if (!pid || pid === "1") break;
  }
  let recordedStarttime = "";
  try {
    recordedStarttime = readFileSync(`${lockPath}.starttime`, "utf8").trim();
  } catch {
    // lock predates the starttime sidecar — liveness falls back to the
    // state/zombie check and kill(0)
  }
  // pidAlive rejects zombies and recycled pids, so "missing" truly means the
  // recorded holder is verifiably gone — never a live "other" session.
  if (!pidAlive(lockPid, recordedStarttime)) return "missing";

  // A LIVE PROCESS IS NOT A LIVE SUPERVISOR. Measured 2026-10-03: an idle `pi` window held
  // the helm for two days with 21 minutes of CPU in total, and because its arm child was
  // long dead nothing could ever reclaim it — so `gna_watch_arm` answered "read-only" to the
  // one session that could actually supervise, and the watch looked perfectly healthy while
  // no session owned it. A pid is a PROXY for "this session is supervising"; the thing itself
  // is the supervisor process. Ask about the thing.
  //
  // Recorded when an arm child starts (`<lock>.child`), cleared when it exits.
  let childPid = "";
  try {
    childPid = readFileSync(`${lockPath}.child`, "utf8").trim();
  } catch {
    // no sidecar: this holder never recorded a supervisor, or predates the rule
  }
  if (!/^[0-9]+$/.test(childPid)) return "missing";   // no verifiable supervisor
  if (!pidAlive(childPid, "")) return "missing";      // supervisor gone — reclaim it
  return "other";
}

// A stale lock (owner dead / zombie / pid reused) is cleared and the helm is
// taken directly, so a leftover lock can never strand supervision. This mirrors
// gleipnir_lock_acquire in bin/vault/gleipnir-lock-lib.sh (pid + starttime sidecar +
// state/.lock-path pointer; the legacy state/.lock is dropped).
function reclaimStaleLock(lockPath: string): void {
  mkdirSync(dirname(lockPath), { recursive: true });
  writeFileSync(lockPath, `${process.pid}\n`);
  rmSync(`${lockPath}.child`, { force: true });   // the old supervisor is not ours
  const starttime = procStarttime(String(process.pid));
  if (starttime) writeFileSync(`${lockPath}.starttime`, `${starttime}\n`);
  const legacyPath = `${state}/.lock`;
  if (legacyPath !== lockPath) {
    try {
      const legacyOwner = readFileSync(legacyPath, "utf8").trim();
      if (legacyOwner === String(process.pid) || !pidAlive(legacyOwner)) {
        rmSync(legacyPath, { force: true });
      }
    } catch {
      // no legacy lock to clear
    }
  }
  writeFileSync(`${state}/.lock-path`, `${lockPath}\n`);
}

// On real process exit (never on in-process /new resets, which reuse the same
// pid and keep the lock), drop the lock this session owns so a dying or killed
// agent cannot leave the helm for everyone after it. A hard kill that skips
// this hook is covered by the next session's reap (zombie/pid-reuse aware).
function releaseLockIfOwned(): void {
  if (lockOwnership() !== "owned") return;
  const lockPath = resolvedLockPath();
  try {
    rmSync(lockPath, { force: true });
    rmSync(`${lockPath}.starttime`, { force: true });
  } catch {
    // best-effort: the next session's reap covers a leftover lock
  }
}

function markLoaded(): void {
  if (lockOwnership() === "other") return;
  mkdirSync(state, { recursive: true });
  writeFileSync(marker, `${extensionVersion}\n${process.pid}\n`);
}

function actionableLine(output: string): string {
  const lines = output.split(/\r?\n/);
  return lines.find((line) => /^(signal:|stale:|check:|heartbeat($|:))/.test(line)) || "";
}

function classifyClose(stdout: string, stderr: string, code: number | null, signal: NodeJS.Signals | null): CloseClassification {
  const combined = `${stdout}\n${stderr}`.trim();
  const reason = actionableLine(combined);
  if (reason) return { kind: "actionable", message: reason };
  const healthy = combined.split(/\r?\n/).find((line) => /^watcher: healthy\b/.test(line));
  if (healthy) {
    return {
      kind: "failure",
      message: `watcher: FAILED - Pi extension arm child found an external healthy watcher instead of owning wake delivery\n${healthy}`,
    };
  }
  const failed = combined.split(/\r?\n/).find((line) => /^watcher: FAILED/.test(line));
  if (failed) return { kind: "failure", message: failed };
  if (signal) {
    return {
      kind: "failure",
      message: `watcher: FAILED - Pi extension arm child ended from ${signal}${combined ? `\n${combined}` : ""}`,
    };
  }
  if (code && code !== 0) {
    return {
      kind: "failure",
      message: `watcher: FAILED - syn-watch-arm.sh exited ${code}${combined ? `\n${combined}` : ""}`,
    };
  }
  return {
    kind: "failure",
    message: "watcher: FAILED - Pi extension arm cycle ended without an actionable reason",
  };
}

function createGeneration(): SessionGeneration {
  return {
    id: ++nextGenerationId,
    stopping: false,
    child: null,
    retryTimer: null,
    retryFailures: 0,
    restoring: false,
    seq: 0,
  };
}

function activateGeneration(generation: SessionGeneration): void {
  activeGeneration = generation;
}

function generationIsLive(generation: SessionGeneration): boolean {
  return activeGeneration === generation && !generation.stopping;
}

function stopGeneration(generation: SessionGeneration): void {
  generation.stopping = true;
  if (generation.retryTimer) clearTimeout(generation.retryTimer);
  generation.retryTimer = null;
  if (generation.child) generation.child.kill("SIGTERM");
  generation.child = null;
}

const cleanupOnProcessExit = () => {
  if (activeGeneration) stopGeneration(activeGeneration);
  releaseLockIfOwned();
};
process.once("exit", cleanupOnProcessExit);


// Pi 1.0's tool contract: the model-facing text is `content`, and THROWING is how a tool
// reports failure — returning an object does not mark it as an error. `output:` reached the
// model as an empty success while the harness called a key that did not exist.
const out = (text: unknown): { content: { type: "text"; text: string }[]; details: undefined } => ({
  content: [{ type: "text", text: String(text) }],
  details: undefined,
});

function isRememberedHelmPane(): boolean {
  const pane = process.env.HERDR_PANE_ID?.trim();
  if (!pane) return false;
  try {
    return readFileSync(helmPaneFile, "utf8").trim() === pane;
  } catch {
    return false;
  }
}

// May the helm take the lock without being asked? Only from nobody: no lock, a dead holder, or the
// stand-in that holds it while no session does (bin/seat/lock-hold.sh, which then yields). A live
// session without an arm child is still somebody; taking from it stays a deliberate gna_watch_arm.
function lockIsFree(): boolean {
  let pid = "";
  try {
    pid = readFileSync(resolvedLockPath(), "utf8").trim();
  } catch {
    return true;
  }
  if (!pid || !pidAlive(pid)) return true;
  const holder = spawnSync("ps", ["-o", "args=", "-p", pid], { encoding: "utf8" });
  return /\bseat\/lock-hold\.sh\b/.test(holder.stdout || "");
}

function rememberHelmPane(): void {
  const pane = process.env.HERDR_PANE_ID?.trim();
  if (!pane) return;
  try {
    writeFileSync(helmPaneFile, `${pane}\n`);
  } catch {
    // best-effort: without it a restarted helm arms once by hand, as before
  }
}

export default function (pi: ExtensionAPI) {
  let generation = createGeneration();
  activateGeneration(generation);
  // True once this process has supervised: it keeps the duty until it quits.
  let helm = false;
  let gaveUpAt = 0;
  let keeper: ReturnType<typeof setInterval> | null = null;

  // A HELM WITH NO ARM CHILD HEARS NOTHING (2026-12-11). The arm raises a wake into one delivery
  // slot and only a waiting client carries it into the session. The client was started by a tool
  // call and dropped for good once five retries were spent, so a wake sat in the slot for a day.
  // Every cycle, a helm session without a child gets one back: the one that armed before (or sits in
  // the helm's pane) once the lock is nobody's, or the machine's own primary holder. A lock held by
  // another live session is never taken.
  //
  // ONLY THE HELM KEEPS AN ARM CLIENT (features council, 2026-12-11). A seat-home Eindri worker OWNS
  // its own seat lock once session start seats it, so arming on "owned" alone gave every pi worker an
  // arm client of its own and sometimes a detached watch daemon beside the helm's. Holding a lock is
  // not being the helm: the helm flag, the helm's remembered herdr pane, or the machine's primary lock
  // (never a seat home's) may arm here. A deliberate `gna_watch_arm` is still honoured — that is a
  // hand asking, not a keeper guessing.
  function keepArmed(): void {
    const owner = generation;
    if (!generationIsLive(owner) || owner.child || owner.retryTimer || owner.restoring) return;
    if (Date.now() - gaveUpAt < armKeepBackoffMs) return;
    const ownership = lockOwnership();
    if (ownership === "other") return;
    const helmish = helm || isRememberedHelmPane();
    if (ownership === "owned") {
      if (!helmish && (isSeatHome() || !isPrimaryLockPath())) return;
    } else if (!(helmish && lockIsFree())) {
      return;
    }
    owner.retryFailures = 0;
    startArm(owner);
  }

  function startKeeper(): void {
    if (keeper) return;
    keeper = setInterval(keepArmed, armKeepMs);
    keeper.unref?.();
  }

  let calmPresentation: RoPresentationState = {
    active: false,
    stockExportRendering: false,
  };
  pi.events?.on?.(RO_PRESENTATION_EVENT, (data) => {
    const next = data as Partial<RoPresentationState>;
    calmPresentation = {
      active: next.active === true,
      stockExportRendering: next.stockExportRendering === true,
    };
  });
  const calmHides = (itemClass: Parameters<typeof roTranscriptClassIsVisible>[0]): boolean =>
    calmPresentation.active &&
    !calmPresentation.stockExportRendering &&
    !roTranscriptClassIsVisible(itemClass);

  // The window's UI, captured from the session's own context so a wake can notify at once
  // (plan 328 step 5); absent in a headless run, where the steer alone is the delivery.
  let lastUi: { notify?: (message: string, level?: string) => void } | undefined;
  let lastWatcherWake = "";
  let lastWatcherWakeAt = 0;
  let lastWatcherWakeDoors = "";
  const WAKE_REPEAT_FLOOR_MS = 10 * 60 * 1000;

  function durableDoors(): string {
    // The doors' CONTENT, not merely their emptiness. A door that had carried the
    // same line since October made every repeated wake look fresh, so one
    // falsehood was re-delivered at every turn boundary (2026-10-24). Freshness is
    // a CHANGE in the doors, or the passing of the floor — never "a door is
    // non-empty".
    let fingerprint = "";
    for (const p of [`${state}/.wake-queue`, `${fmHome}/.agents/state/.wake-queue`]) {
      try {
        fingerprint += readFileSync(p, "utf8");
      } catch {
        // absent queue reads as empty
      }
      fingerprint += "\u0000";
    }
    return fingerprint;
  }

  async function sendWake(
    owner: SessionGeneration,
    message: string,
  ): Promise<void> {
    if (!generationIsLive(owner)) return;
    // Deliver an identical wake only when the durable doors have CHANGED since the
    // last one, or the floor has passed: a repeat with unchanged doors is the same
    // news the primary already handled, and re-sending it floods the follow-up
    // queue one-per-prompt.
    const doors = durableDoors();
    const repeated =
      message === lastWatcherWake &&
      doors === lastWatcherWakeDoors &&
      Date.now() - lastWatcherWakeAt < WAKE_REPEAT_FLOOR_MS;
    if (repeated) return;
    lastWatcherWake = message;
    lastWatcherWakeAt = Date.now();
    lastWatcherWakeDoors = doors;
    // PEOPLE FIRST (plan 328 step 5). A `followUp` waits until the running turn has finished
    // every tool, so a spoken todo sat unseen behind a long turn while the queue already held
    // it. When a person's line (voice) or an errand's question (ask) is waiting, the wake is
    // delivered as a `steer` — after the current tool calls, not after the whole turn — and
    // the window is told at once. Reports alone still wait for the turn boundary.
    const people = peopleWaiting();
    // PLAN 344: a CRITICAL alarm steers too. Its class stays `report`; only the delivery changes.
    const person = people.voice > 0 || people.ask > 0;
    const urgent = person || people.critical > 0;
    const shape =
      `voice ${people.voice} · ask ${people.ask} · report ${people.report}` +
      (people.critical > 0 ? ` · critical ${people.critical}` : "");
    if (urgent) {
      try {
        const why = person ? "a person is waiting in the wake queue" : "a CRITICAL alarm is in the wake queue";
        lastUi?.notify?.(`Gná: ${shape} — ${why}`, "warning");
      } catch {
        // a notification is a courtesy; the steer below is the delivery
      }
    }
    const content = encodeRoddOperationalInput(
      "watcher",
      `BROKK WATCHER WAKE${urgent ? ` (${person ? "people first" : "critical"} — ${shape})` : ""}: ${message}\n\nRun bin/time/saga-wake-drain.sh first and handle the queued wake. Watcher continuity is extension-owned.`,
    );
    await pi.sendUserMessage(content, { deliverAs: urgent ? "steer" : "followUp" });
  }

  // The drain's own read-only verb names the classes, so the extension keeps no second
  // classifier (plan 328): `saga-wake-drain.sh classes` → `voice=N ask=N report=N`.
  function peopleWaiting(): { voice: number; ask: number; report: number; critical: number } {
    const none = { voice: 0, ask: 0, report: 0, critical: 0 };
    try {
      const result = spawnSync("bash", [join(fmRoot, "bin", "time", "saga-wake-drain.sh"), "classes"], {
        cwd: fmRoot,
        encoding: "utf8",
        timeout: 5_000,
        env: { ...process.env, BROKK_HOME: fmHome, BROKK_STATE_OVERRIDE: state, BROKK_ROOT_OVERRIDE: fmRoot },
      });
      if (result.status !== 0) return none;
      const row = (result.stdout || "").trim();
      const count = (name: string): number => {
        const m = new RegExp(`(?:^|\\s)${name}=(\\d+)`).exec(row);
        return m ? Number(m[1]) : 0;
      };
      return { voice: count("voice"), ask: count("ask"), report: count("report"), critical: count("critical") };
    } catch {
      return none;
    }
  }

  function confirmHandlingDelivery(recovery: { generation: string; watcherPid: string }): {
    ok: boolean;
    detail: string;
  } {
    try {
      const result = spawnSync(
        "bash",
        [armScript, "--handling-delivered", recovery.generation, "--watcher-pid", recovery.watcherPid],
        {
          cwd: fmRoot,
          encoding: "utf8",
          env: { ...process.env, BROKK_HOME: fmHome, BROKK_STATE_OVERRIDE: state, BROKK_ROOT_OVERRIDE: fmRoot },
        },
      );
      if (result.status === 0) return { ok: true, detail: "" };
      const stderr = (result.stderr || "").trim();
      return {
        ok: false,
        detail: `watcher: FAILED - handling delivery confirmation was rejected (status=${result.status ?? "none"} generation=${recovery.generation} watcherPid=${recovery.watcherPid})${stderr ? `\n${stderr}` : ""}`,
      };
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      return {
        ok: false,
        detail: `watcher: FAILED - handling delivery confirmation could not be executed (generation=${recovery.generation} watcherPid=${recovery.watcherPid})\n${message}`,
      };
    }
  }

  function confirmHandlingDeliveryWithRetry(
    owner: SessionGeneration,
    recovery: { generation: string; watcherPid: string },
  ): { ok: boolean; detail: string } {
    const snapshot = (): { generation: string; watcherPid: string } => {
      const current = owner.child ? armRecovery.get(owner.child) : undefined;
      return current ?? recovery;
    };
    const first = confirmHandlingDelivery(snapshot());
    if (first.ok) return first;
    return confirmHandlingDelivery(snapshot());
  }

  // CATCH-UP ON RE-ARM (plan 58 Phase 3). The moment Gná re-arms the watcher
  // after a flap, sweep the handoff shelves immediately — before the arm child
  // is spawned — so recovery reconciles what the dead window missed even if the
  // arm child never becomes ready. Idempotent via the shared delivery ledger
  // (bin/agents/eindri-wake-lib.sh); the arm script sweeps again on its own cycle.
  function sweepHandoffCatchUp(): void {
    if (!existsSync(`${fmRoot}/bin/agents/eindri-handoff.sh`)) return;
    try {
      spawnSync("bash", [`${fmRoot}/bin/agents/eindri-handoff.sh`, "sweep"], {
        cwd: fmRoot,
        encoding: "utf8",
        env: { ...process.env, BROKK_HOME: fmHome, BROKK_ROOT_OVERRIDE: fmRoot, BROKK_STATE_OVERRIDE: state },
      });
    } catch {
      // best-effort: the arm's own cycle sweeps again, and the wake is durable
    }
  }

  function offerWakeToBranch(message: string): boolean {
    const heartbeat = /^heartbeat($|:)/.test(message);
    // A check-kind close (merge-confirmation polls, Relay mentions,
    // credential/auth failures, and every other legitimately main-only
    // class - docs/pi-supervision-branch.md) is never routed to the branch
    // even when other currently-unread rows are individually eligible: this
    // watcher cycle's own triggering event stays on main, exactly as before
    // scopeForSkuldWake stopped letting a co-present check row veto the
    // whole scan. That relaxation is what lets an UNRELATED eligible
    // signal/stale row still reach the branch on this cycle; it must never
    // also let a check-kind trigger itself slip past main's delivery.
    const isCheckTrigger = /^check:/.test(message);
    const scope = scopeForSkuldWake(state, heartbeat);
    const eligible = !isCheckTrigger && scope.eligible;
    const offer = createSkuldDispatchOffer(message, scope.projects, heartbeat, eligible);
    pi.events?.emit?.(SKULD_BRANCH_DISPATCH_EVENT, offer);
    return offer.accepted;
  }

  async function deliverActionableWake(
    owner: SessionGeneration,
    message: string,
    repairFailed: boolean,
    recovery?: { generation: string; watcherPid: string },
  ): Promise<void> {
    if (!generationIsLive(owner)) return;
    if (recovery) {
      const confirmed = confirmHandlingDeliveryWithRetry(owner, recovery);
      if (!confirmed.ok) {
        const watcherPid = recovery.watcherPid;
        if (!pidAlive(watcherPid)) {
          await retireArm(owner.child);
        }
        await sendWake(owner, `${message}\n\n${confirmed.detail}`);
        return;
      }
    }
    if (!repairFailed && offerWakeToBranch(message)) return;
    await sendWake(owner, message);
  }

  function surfaceFailure(owner: SessionGeneration, message: string): void {
    void sendWake(owner, message).catch(() => {
      // Pi owns delivery errors; continuity restoration never waits on prompting.
    });
  }

  function retryDelay(attempt: number): number {
    return Math.min(retryMaxMs, retryBaseMs * 2 ** Math.max(0, attempt - 1));
  }

  function waitForRetry(attempt: number): Promise<void> {
    return new Promise((resolveRetry) => {
      const timer = setTimeout(resolveRetry, retryDelay(attempt));
      timer.unref();
    });
  }

  function waitForReadiness(armChild: ChildProcess): Promise<boolean> {
    const readiness = armReadiness.get(armChild);
    if (!readiness) return Promise.resolve(false);
    return new Promise((resolveReady) => {
      const timer = setTimeout(() => resolveReady(false), armReadyTimeoutMs);
      timer.unref();
      void readiness.then((ready) => {
        clearTimeout(timer);
        resolveReady(ready);
      });
    });
  }

  async function retireArm(armChild: ChildProcess | null): Promise<boolean> {
    if (!armChild) return true;
    armChild.kill("SIGTERM");
    const closed = armClose.get(armChild);
    if (!closed) return false;
    if (await closedWithin(closed)) return true;
    // It ignored SIGTERM. Two arms must never stand, so it is not left to live.
    armChild.kill("SIGKILL");
    return closedWithin(closed);
  }

  function closedWithin(closed: Promise<void>): Promise<boolean> {
    return new Promise((resolveRetired) => {
      const timer = setTimeout(() => resolveRetired(false), armRetireTimeoutMs);
      timer.unref();
      void closed.then(() => {
        clearTimeout(timer);
        resolveRetired(true);
      });
    });
  }

  // A slow successor stays the one arm while the wake it was spawned after is delivered. Ready late: the
  // handling is confirmed then. Still silent at the slow limit: that IS a failure — it is retired, named and
  // replaced, and the replacement is watched the same way, `retryLimit` times at most.
  function watchSlowArm(owner: SessionGeneration, armChild: ChildProcess, attempt = 0): void {
    const timer = setTimeout(() => {
      void (async () => {
        if (!generationIsLive(owner) || owner.child !== armChild) return;
        const wasRestoring = owner.restoring;
        owner.restoring = true; // its close is ours to answer, not the close handler's
        const retired = await retireArm(armChild);
        owner.restoring = wasRestoring;
        if (!generationIsLive(owner)) return;
        const failure = "watcher: FAILED - Pi extension could not verify a ready successor watcher";
        if (!retired) {
          surfaceFailure(owner, `${failure}\nwatcher: FAILED - the unready successor arm did not exit`);
          return;
        }
        surfaceFailure(owner, `${failure}\nwatcher: retired it after ${armSlowTimeoutMs}ms of silence`);
        if (attempt >= retryLimit) return;
        startArm(owner, String(armChild.pid ?? ""));
        if (owner.child) watchSlowArm(owner, owner.child, attempt + 1);
      })();
    }, Math.max(0, armSlowTimeoutMs - armReadyTimeoutMs));
    timer.unref();
    void armReadiness.get(armChild)?.then((ready) => {
      clearTimeout(timer);
      const recovery = armRecovery.get(armChild);
      if (ready && recovery && generationIsLive(owner)) confirmHandlingDelivery(recovery);
    });
  }

  async function restoreAfterActionableClose(owner: SessionGeneration, predecessorArmPid: string): Promise<{
    failure: string;
    recovery?: { generation: string; watcherPid: string };
  }> {
    let failure = "";
    for (let attempt = 0; attempt <= retryLimit; attempt += 1) {
      if (!generationIsLive(owner)) return { failure: "" };
      // Attach, never spawn: the systemd arm is the watcher and this session owns the lock.
      if (lockOwnership() === "owned" && systemdArmHeld()) return { failure: "" };
      const replacement = startArm(owner, predecessorArmPid);
      const successorChild = owner.child;
      if (replacement.ok && successorChild && await waitForReadiness(successorChild)) {
        return { failure: "", recovery: armRecovery.get(successorChild) };
      }
      // Silent but still running: slow, not failed.
      if (replacement.ok && successorChild && successorChild.exitCode === null && successorChild.signalCode === null) {
        watchSlowArm(owner, successorChild);
        return { failure: "" };
      }
      if (replacement.ok) {
        failure = "watcher: FAILED - Pi extension could not verify a ready successor watcher";
        if (!(await retireArm(successorChild))) {
          return {
            failure: `${failure}\nwatcher: FAILED - Pi extension could not restore watcher continuity because the unready successor arm did not exit within ${armRetireTimeoutMs}ms`,
          };
        }
      } else {
        failure = /(?:read-only|no live session)/.test(replacement.message)
          ? `watcher: FAILED - Pi extension cannot restore continuity because this session no longer owns the lock\n${replacement.message}`
          : `watcher: FAILED - Pi extension could not start the successor watcher cycle\n${replacement.message}`;
        if (/(?:read-only|no live session)/.test(replacement.message)) break;
      }
      if (attempt === retryLimit) break;
      await waitForRetry(attempt + 1);
    }
    return { failure: `${failure}\nwatcher: FAILED - Pi extension could not restore watcher continuity after ${retryLimit} retries` };
  }

  function scheduleRetry(owner: SessionGeneration, message: string, predecessorArmPid: string): void {
    if (!generationIsLive(owner) || owner.child || owner.retryTimer) return;
    const ownership = lockOwnership();
    if (ownership !== "owned") {
      gaveUpAt = Date.now();
      surfaceFailure(owner, `watcher: FAILED - Pi extension cannot restore continuity because this session no longer owns the lock\n${message}`);
      return;
    }
    owner.retryFailures += 1;
    if (owner.retryFailures > retryLimit) {
      gaveUpAt = Date.now();
      surfaceFailure(owner, `watcher: FAILED - Pi extension could not restore watcher continuity after ${retryLimit} retries\n${message}`);
      return;
    }
    const timer = setTimeout(() => {
      if (owner.retryTimer === timer) owner.retryTimer = null;
      if (!generationIsLive(owner)) return;
      const result = startArm(owner, predecessorArmPid);
      if (!result.ok) {
        surfaceFailure(owner, `watcher: FAILED - Pi extension could not launch a continuity retry\n${result.message}`);
      }
    }, retryDelay(owner.retryFailures));
    timer.unref();
    owner.retryTimer = timer;
  }

  function startArm(owner: SessionGeneration, predecessorArmPid = ""): ArmResult {
    if (!generationIsLive(owner)) return { ok: false, message: shuttingDownMessage };
    const ownership = lockOwnership();
    if (ownership === "other") return { ok: false, message: "watcher: read-only - session lock is held by another brokk session" };
    if (ownership === "missing") {
      // No verifiably-live holder: the recorded owner is dead, a zombie, or a
      // recycled pid. Reclaim the helm directly (was: punt to
      // saga-session-start.sh) so a leftover lock never strands supervision.
      reclaimStaleLock(resolvedLockPath());
      return startArm(owner, predecessorArmPid);
    }
    markLoaded();
    helm = true;
    rememberHelmPane();
    if (owner.child) {
      return {
        ok: true,
        message: `watcher: unchanged - Pi extension already owns an arm child; no manual re-arm needed; ${repairOnlyHint}`,
      };
    }
    if (owner.retryTimer) {
      return {
        ok: true,
        message: `watcher: unchanged - Pi extension already owns a scheduled continuity retry; no manual re-arm needed; ${repairOnlyHint}`,
      };
    }
    sweepHandoffCatchUp();
    const id = ++owner.seq;
    const spawnRoot = supervisorRoot();
    const env = {
      ...process.env,
      BROKK_HOME: fmHome,
      BROKK_ROOT_OVERRIDE: spawnRoot,
      BROKK_CONFIG_OVERRIDE: config,
      BROKK_WATCH_ARM_SCRIPT: `${spawnRoot}/bin/pi/syn-watch-arm.sh`,
      BROKK_WATCH_PREDECESSOR_ARM_PID: predecessorArmPid,
      BROKK_SESSION_PID: String(process.pid),
    };
    const armChild = spawn("bash", ["-lc", "config_dir=\"${BROKK_CONFIG_OVERRIDE:-$BROKK_HOME/config}\"; [ -f \"$config_dir/x-mode.env\" ] && . \"$config_dir/x-mode.env\"; c=\"\"; [ -r \"$BROKK_ROOT_OVERRIDE/bin/pi/arm-pin-lib.sh\" ] && . \"$BROKK_ROOT_OVERRIDE/bin/pi/arm-pin-lib.sh\" && arm_pin_client c; exec \"${c:-$BROKK_WATCH_ARM_SCRIPT}\" --restart"], {
      cwd: spawnRoot,
      env,
      stdio: ["ignore", "pipe", "pipe"],
    });
    owner.child = armChild;
    // Record WHICH supervisor this session owns. Without this the lock can only say "a pi
    // process exists", which is exactly the claim that let an idle window hold the helm.
    try {
      writeFileSync(`${resolvedLockPath()}.child`, `${armChild.pid}\n`);
    } catch {
      // best-effort: an unwritable sidecar falls back to the old pid-only rule
    }
    let stdout = "";
    let stderr = "";
    let settled = false;
    let readinessSettled = false;
    let resolveReadiness: (ready: boolean) => void = () => {};
    let resolveClosed: () => void = () => {};
    const readiness = new Promise<boolean>((resolveReady) => {
      resolveReadiness = resolveReady;
    });
    armReadiness.set(armChild, readiness);
    const closed = new Promise<void>((resolveClosedChild) => {
      resolveClosed = resolveClosedChild;
    });
    armClose.set(armChild, closed);
    const settleReadiness = (ready: boolean): void => {
      if (readinessSettled) return;
      readinessSettled = true;
      resolveReadiness(ready);
    };
    const observeEstablishedArm = (): void => {
      const combined = `${stdout}\n${stderr}`;
      const recovery = combined.match(/^watcher: started pid=([0-9]+).* recovery-generation=([A-Za-z0-9._-]+)$/m);
      if (recovery) armRecovery.set(armChild, { watcherPid: recovery[1], generation: recovery[2] });
      if (/^watcher: (?:started|attached)\b/m.test(combined)) {
        settleReadiness(true);
      }
    };
    const releaseChild = (): void => {
      if (owner.child !== armChild) return;
      owner.child = null;
      // The supervisor is gone, so the helm is unowned by anything real. Leaving the sidecar
      // would keep naming a dead child and make the NEXT session look like a live "other".
      try {
        rmSync(`${resolvedLockPath()}.child`, { force: true });
      } catch {
        // best-effort
      }
    };
    armChild.stdout.on("data", (chunk: Buffer) => {
      stdout += chunk.toString();
      observeEstablishedArm();
    });
    armChild.stderr.on("data", (chunk: Buffer) => {
      stderr += chunk.toString();
      observeEstablishedArm();
    });
    // `close` waits for every holder of the pipes, and a killed client can leave a `sleep` or a sweep holding
    // them for seconds. The client's own exit is what ends it: drain briefly, then drop the pipes.
    armChild.on("exit", () => {
      setTimeout(() => {
        armChild.stdout.destroy();
        armChild.stderr.destroy();
      }, armDrainMs).unref();
    });
    armChild.on("close", (code: number | null, signal: NodeJS.Signals | null) => {
      if (settled) return;
      settled = true;
      resolveClosed();
      settleReadiness(false);
      releaseChild();
      if (!generationIsLive(owner)) return;
      const classification = classifyClose(stdout, stderr, code, signal);
      const predecessor = String(armChild.pid ?? "");
      if (classification.kind === "actionable") {
        if (owner.restoring) return;
        owner.retryFailures = 0;
        owner.restoring = true;
        void (async () => {
          try {
            const restoration = await restoreAfterActionableClose(owner, predecessor);
            if (!generationIsLive(owner)) return;
            const message = restoration.failure ? `${classification.message}\n\n${restoration.failure}` : classification.message;
            await deliverActionableWake(owner, message, Boolean(restoration.failure), restoration.recovery);
          } catch (error) {
            const detail = error instanceof Error ? error.message : String(error);
            surfaceFailure(owner, `watcher: FAILED - Pi extension could not deliver an actionable wake\n${detail}`);
          } finally {
            if (generationIsLive(owner)) owner.restoring = false;
          }
        })();
        return;
      }
      if (owner.restoring) return;
      scheduleRetry(owner, classification.message, predecessor);
    });
    armChild.on("error", (error: Error) => {
      if (settled) return;
      settled = true;
      resolveClosed();
      settleReadiness(false);
      releaseChild();
      if (!generationIsLive(owner)) return;
      if (owner.restoring) return;
      scheduleRetry(owner, `watcher: FAILED - Pi extension arm child ${id} failed: ${error.message}`, String(armChild.pid ?? ""));
    });
    return {
      ok: true,
      message: `watcher: started Pi extension arm child ${id}; future ordinary re-arms are automatic; ${repairOnlyHint}`,
    };
  }

  pi.on?.("session_start", (_event: unknown, ctx?: { ui?: { notify?: (message: string, level?: string) => void } }) => {
    if (ctx?.ui) lastUi = ctx.ui;
    if (generation.stopping) generation = createGeneration();
    activateGeneration(generation);
    markLoaded();
    seatTheSession();
    startKeeper();
  });

  // A NEW WINDOW MUST SEE WHAT WAITED FOR IT.
  //
  // Measured 2026-10-03: `state/.wake-queue` held a wake from 2026-10-01 that was never
  // presented to anyone, and the reason is here — NOBODY RAN THE DOOR. `bin/time/saga-session-start.sh`
  // drains the queue, seeds the digest and raises the bridge, but no extension ever EXECUTED it:
  // four of them mentioned it in a comment and none called it. So the queue was durable, the drain
  // door worked perfectly when a human ran it by hand, and the delivery half of supervision was
  // simply not wired to anything.
  //
  // Best-effort and never fatal: a session that cannot seat is still a session. The digest and the
  // wake list go into the context so a fresh window opens knowing what was waiting.
  //
  // It runs in the BACKGROUND (execFile, not execFileSync). Measured 2026-12-07 on a dev seat with
  // 44 worktrees: the digest took 49-60 s, and while it ran synchronously pi drew nothing and
  // answered nothing, so a fresh session looked dead for two minutes. Nothing here reads the
  // digest's output, so waiting on it bought nothing.
  function seatTheSession(): void {
    const ctxState = process.env.YMIR_STATE_DIR?.trim() || `${resolvedLockPath().split("/.local/")[0]}/.local/state/ymir`;
    const shout = (e: any) =>
      // Deliberately swallowed, and deliberately SHOUTED: a gate that cannot start must say so,
      // because "the door failed" and "the door was never called" look identical from outside.
      console.error(
        `gna-pi-watch: could not run bin/time/saga-session-start.sh — ${
          String(e?.stderr || e?.message || e).split("\n")[0]
        }. Wakes in the queue may wait until a human runs it.`,
      );
    try {
      const child = execFile(
        "bash",
        [join(resolvedRoot(), "bin", "time", "saga-session-start.sh")],
        {
          encoding: "utf8",
          timeout: 120_000,
          maxBuffer: 16 * 1024 * 1024,
          env: { ...process.env, YMIR_STATE_DIR: ctxState },
        },
        (err, _stdout, stderr) => {
          if (err) shout({ ...err, stderr: stderr || (err as any).stderr, message: err.message });
        },
      );
      child.stdin?.end();
    } catch (e: any) {
      shout(e);
    }
  }
  pi.on?.("session_shutdown", () => {
    if (keeper) clearInterval(keeper);
    keeper = null;
    stopGeneration(generation);
  });

  pi.registerCommand?.("gna-watch-arm", {
    description: "Arm brokk watcher supervision through the Pi extension instead of foreground bash.",
    handler: async (_args, ctx) => {
      if (ctx?.ui) lastUi = ctx.ui;
      const result = startArm(generation);
      ctx.ui.notify(result.message, result.ok ? "info" : "warning");
    },
  });

  pi.registerTool?.({
    name: "gna_watch_arm",
    label: "Arm brokk watcher",
    description: "Start the first required Pi watcher cycle, or repair one only after a notification says the cycle is missing, failed, or unhealthy. Do not call after ordinary work or ordinary notifications; the Pi extension re-arms automatically. Never run bin/pi/syn-watch-arm.sh through bash.",
    promptSnippet: "Start the first required Pi watcher cycle or repair a cycle reported missing, failed, or unhealthy; ordinary re-arming is automatic.",
    promptGuidelines: [
      "Call gna_watch_arm only for the first required cycle or after a notification says the cycle is missing, failed, or unhealthy. Do not call it after ordinary work, turn completion, or ordinary signal, stale, check, or heartbeat handling because the Pi extension owns re-arming. Never run bin/pi/syn-watch-arm.sh through bash.",
    ],
    parameters: Type.Object({}),
    renderShell: "self",
    renderCall: (_args, theme, context) => {
      if (calmHides("assistant-tool-call")) return new Container();
      if (calmPresentation.stockExportRendering) {
        return new Text(theme.fg("toolTitle", theme.bold("gna_watch_arm")), 0, 0);
      }
      const state = context.state as WatchToolShellState;
      state.call = new Text(theme.fg("toolTitle", theme.bold("gna_watch_arm")), 0, 0);
      return refreshWatchToolShell(state, theme, context);
    },
    renderResult: (result, _options, theme, context) => {
      if (calmHides("tool-result")) return new Container();
      const output = result.content
        .filter((item) => item.type === "text")
        .map((item) => item.text)
        .join("\n");
      if (calmPresentation.stockExportRendering) {
        return new Text(theme.fg("toolOutput", output), 0, 0);
      }
      const state = context.state as WatchToolShellState;
      state.result = output
        ? new Text(theme.fg("toolOutput", output), 0, 0)
        : new Container();
      refreshWatchToolShell(state, theme, context);
      return new Container();
    },
    execute: async () => {
      const result = startArm(generation);
      return {
        content: [{ type: "text", text: result.message }],
        details: result,
      };
    },
  });

  markLoaded();
}
