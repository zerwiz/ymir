/* The House gate's shared hand (plan 259 §15.9, track C — extending the house).
 *
 * Every room of the House gate is a VIEW and a set of ACTIONS over what the house already has:
 * the skill shelves, the seat render, the pi extensions, the record doors, the install roads, the
 * home. None of them keeps a second copy. What they share lives here: how a door is run (bounded,
 * so a grandchild holding a pipe can never hang the gate), how an action is warded (this machine's
 * own window only), and how a change to the home is shipped (bin/vault/home-sync.sh, named paths).
 */
import { existsSync, readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';

export interface HouseCtx {
  /** The checkout (or pinned release) the gate is served from: every door is run from here. */
  root: string;
  /** The operator's private home ($YMIR_HOME). */
  home: string;
  /** The peer address of the request (loopback is the only one an action accepts). */
  peer: string;
}

export interface Room {
  id: string;
  label: string;
  /** One line a person reads on the House index. */
  deck: string;
  /** The routes this room answers, for the JSON contract Bilskirnir and Landviði read. */
  routes: { method: 'GET' | 'POST'; path: string; does: string }[];
  /** Answer a request under /api/house/<id>…, or null when the path is not this room's. */
  handle(sub: string, req: Request, url: URL, ctx: HouseCtx): Promise<Response | null>;
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });
}

/** The home, resolved the way the gate resolves it (YMIR_HOME, else the default home). */
export function homeRoot(): string {
  if (process.env.YMIR_HOME) return resolve(process.env.YMIR_HOME);
  if (process.env.YMIR_HOARD) return resolve(process.env.YMIR_HOARD, '..');
  return join(homedir(), 'Documents', 'ymirhome');
}

export function readText(path: string): string {
  try {
    return readFileSync(path, 'utf8');
  } catch {
    return '';
  }
}

/** An action answers only this machine's own window: a loopback peer and host, same origin, a JSON body. */
export function ownWindowOnly(req: Request, peer: string): Response | null {
  const bare = peer.replace(/^::ffff:/, '');
  const url = new URL(req.url);
  if (!['127.0.0.1', '::1'].includes(bare) || !['localhost', '127.0.0.1', '[::1]'].includes(url.hostname) ||
      ['forwarded', 'x-forwarded-for', 'cf-connecting-ip'].some((k) => req.headers.has(k))) {
    return json({ ok: false, error: 'this action is taken only from this machine’s own window' }, 403);
  }
  if (req.headers.get('origin') !== url.origin || req.headers.get('sec-fetch-site') === 'cross-site') {
    return json({ ok: false, error: 'a same-origin request from the hall is required' }, 403);
  }
  if (!(req.headers.get('content-type') ?? '').includes('application/json')) {
    return json({ ok: false, error: 'a JSON body is required' }, 415);
  }
  return null;
}

export async function body<T>(req: Request): Promise<T> {
  return (await req.json().catch(() => ({}))) as T;
}

export interface RunResult {
  code: number;
  out: string;
  err: string;
  timedOut: boolean;
}

/** Run a door, bounded. The read races a timer, so a child that leaves a grandchild holding the
 * pipe cannot hang the gate (the /api/core-four lesson, 2026-11-06). */
export async function run(
  cmd: string[],
  opts: { cwd: string; timeoutMs?: number; env?: Record<string, string>; stdin?: string },
): Promise<RunResult> {
  const timeoutMs = opts.timeoutMs ?? 20_000;
  let proc: ReturnType<typeof Bun.spawn>;
  try {
    proc = Bun.spawn(cmd, {
      cwd: opts.cwd,
      stdout: 'pipe',
      stderr: 'pipe',
      stdin: opts.stdin === undefined ? 'ignore' : new Blob([opts.stdin]),
      env: { ...process.env, ...(opts.env ?? {}) },
    });
  } catch (e) {
    return { code: 127, out: '', err: String((e as Error).message ?? e), timedOut: false };
  }
  let timedOut = false;
  const timer = new Promise<'timeout'>((r) => setTimeout(() => r('timeout'), timeoutMs));
  const work = Promise.all([
    new Response(proc.stdout as ReadableStream).text(),
    new Response(proc.stderr as ReadableStream).text(),
    proc.exited,
  ]);
  const won = await Promise.race([work, timer]);
  if (won === 'timeout') {
    timedOut = true;
    try { proc.kill(); } catch { /* already gone */ }
    return { code: 124, out: '', err: `timed out after ${Math.round(timeoutMs / 1000)} s`, timedOut };
  }
  const [out, err, code] = won;
  return { code, out, err, timedOut };
}

/** A door of the repo, by its path under the root (bin/…), run with bash. */
export function door(ctx: HouseCtx, rel: string): string {
  return join(ctx.root, rel);
}

export function doorExists(ctx: HouseCtx, rel: string): boolean {
  return existsSync(door(ctx, rel));
}

/** Ship named paths of the home through the one door (pull first, commit named paths, push). */
export async function homeShip(ctx: HouseCtx, msg: string, paths: string[]): Promise<{ ok: boolean; said: string }> {
  if (process.env.HOUSE_NO_SHIP === '1') return { ok: true, said: 'shipping skipped (HOUSE_NO_SHIP=1)' };
  const r = await run(['bash', door(ctx, 'bin/vault/home-sync.sh'), 'ship', msg, ...paths], {
    cwd: ctx.home,
    timeoutMs: 120_000,
    env: { YMIR_HOME: ctx.home },
  });
  const said = (r.out + r.err).trim().split('\n').slice(-4).join('\n');
  return { ok: r.code === 0, said };
}

/** A one-line, simple-YAML reader for the generated files the house writes (key: "value"). */
export function unquote(v: string): string {
  const t = v.trim();
  if (t.startsWith('"') && t.endsWith('"')) return t.slice(1, -1).replace(/\\"/g, '"').replace(/\\\\/g, '\\');
  return t;
}
