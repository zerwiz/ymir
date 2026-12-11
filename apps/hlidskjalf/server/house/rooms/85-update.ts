/* Gróa's update loop, read-only — what is being proved, the last flip, how far behind, and what it costs — for
 * Bilskirnir's Library (plan 259 §15.14).
 *
 * Every answer is read from the record the house already keeps; nothing here runs an update or a proof:
 *   the release      bin/engine/release.sh status (current, previous, every kept release and whether it is proved);
 *                    the last flip is when the `current` link was last moved
 *   being proved     a kept release with no `.release-proved` mark while `release.sh build|prove` runs, and the
 *                    proof ledger ($YMIR_PROOFS_DIR, written on the seat that proves — the heart)
 *   behind           main's head (`git ls-remote`, the source tree's origin) against the release's sha, counted in the
 *                    source tree's history when this seat has main's commit; otherwise "not known", never 0
 *   cost             Gróa's own log ($YMIR_HOME/state/groa-agent.log): each tick's start, finish, seconds, exit code,
 *                    the `from → to` it was moving, the guard that stopped it, and each step's seconds
 *
 *   GET /api/house/update      {release, proving, behind, groa}   (remembered one minute; `behind` five)
 */
import { existsSync, lstatSync, readdirSync, statSync } from 'node:fs';
import { homedir } from 'node:os';
import { basename, dirname, join } from 'node:path';
import { door, json, readText, run, type HouseCtx, type Room } from '../lib.ts';

export interface Tick {
  start: string;
  end: string | null;
  seconds: number | null;
  rc: number | null;
  from: string | null;
  to: string | null;
  guard: string | null;
  steps: { label: string; seconds: number; ok: boolean }[];
}

/** Gróa's log, newest tick last. A tick opens with "── <iso> tick · …" and closes with "── <iso> tick finished (rc N)". */
export function parseTicks(log: string): Tick[] {
  const ticks: Tick[] = [];
  let cur: Tick | null = null;
  for (const line of log.split('\n')) {
    let m = line.match(/^── (\S+) tick · /);
    if (m) {
      cur = { start: m[1], end: null, seconds: null, rc: null, from: null, to: null, guard: null, steps: [] };
      ticks.push(cur);
      continue;
    }
    if (!cur) continue;
    m = line.match(/^── (\S+) tick finished \(rc (\d+)\)/);
    if (m) {
      cur.end = m[1];
      cur.rc = Number(m[2]);
      const s = (Date.parse(cur.end) - Date.parse(cur.start)) / 1000;
      cur.seconds = Number.isFinite(s) && s >= 0 ? Math.round(s) : null;
      continue;
    }
    m = line.match(/^GUARD:\s*(.+)$/);
    if (m) {
      cur.guard = m[1].trim();
      const ft = m[1].match(/\((\w+) → (\w+)\)/);
      if (ft) { cur.from = ft[1]; cur.to = ft[2]; }
      continue;
    }
    m = line.match(/step ([a-z0-9-]+): (ok|FAIL|failed|timed out)[^0-9]*(\d+)s/i);
    if (m) cur.steps.push({ label: m[1], seconds: Number(m[3]), ok: m[2].toLowerCase() === 'ok' });
  }
  return ticks;
}

export interface ReleaseStatus {
  current: string | null;
  previous: string | null;
  kept: { sha: string; proved: boolean }[];
}

export function parseReleaseStatus(text: string): ReleaseStatus {
  const row = text.match(/^\s*"([^"]*)","([^"]*)","[^"]*"\s*$/m);
  const kept: ReleaseStatus['kept'] = [];
  let inList = false;
  for (const line of text.split('\n')) {
    if (/^releases:/.test(line)) { inList = true; continue; }
    const m = inList ? line.match(/^\s+(\S+)\s+(proved|adopted|\S+)/) : null;
    if (m) kept.push({ sha: m[1], proved: m[2] === 'proved' });
  }
  return { current: row?.[1] || null, previous: row?.[2] || null, kept };
}

function tail(path: string, bytes: number): string {
  const text = readText(path);
  return text.length > bytes ? text.slice(text.length - bytes) : text;
}

const MEMO = new Map<string, { at: number; value: unknown }>();
async function memo<T>(key: string, ms: number, fn: () => Promise<T>): Promise<T> {
  const hit = MEMO.get(key);
  if (hit && Date.now() - hit.at < ms) return hit.value as T;
  const value = await fn();
  MEMO.set(key, { at: Date.now(), value });
  return value;
}

/** The tree a release was built from: its history counts how far behind a release is. */
function sourceTree(ctx: HouseCtx): string {
  if (process.env.YMIR_SOURCE_TREE) return process.env.YMIR_SOURCE_TREE;
  return existsSync(join(ctx.root, '.git')) ? ctx.root : join(homedir(), 'ymir');
}

async function behind(ctx: HouseCtx, currentSha: string | null) {
  const answer = await memo(`behind:${currentSha}`, 5 * 60_000, () => countBehind(ctx, currentSha));
  // an answer is remembered; a failure to read main (the network) is asked again on the next read
  if (answer.main === null) MEMO.delete(`behind:${currentSha}`);
  return answer;
}

async function countBehind(ctx: HouseCtx, currentSha: string | null): Promise<{ main: string | null; release: string | null; count: number | null; how: string }> {
  {
    const tree = sourceTree(ctx);
    const url = (await run(['git', '-C', tree, 'remote', 'get-url', 'origin'], { cwd: tree, timeoutMs: 5_000 })).out.trim();
    if (!url) return { main: null, release: currentSha, count: null, how: 'not known: the source tree has no origin' };
    const ls = await run(['git', 'ls-remote', url, 'refs/heads/main'], { cwd: tree, timeoutMs: 15_000 });
    const main = ls.out.split(/\s/)[0] || null;
    if (!main || !currentSha) return { main, release: currentSha, count: null, how: main ? 'not known: no current release' : 'not known: main could not be read' };
    if (main.startsWith(currentSha)) return { main, release: currentSha, count: 0, how: 'the release is main' };
    const have = await run(['git', '-C', tree, 'cat-file', '-e', `${main}^{commit}`], { cwd: tree, timeoutMs: 5_000 });
    if (have.code !== 0) return { main, release: currentSha, count: null, how: 'not known: this seat has not fetched main’s newest commit' };
    const n = await run(['git', '-C', tree, 'rev-list', '--count', `${currentSha}..${main}`], { cwd: tree, timeoutMs: 15_000 });
    const count = n.code === 0 ? Number(n.out.trim()) : null;
    return { main, release: currentSha, count: Number.isFinite(count) ? count : null, how: 'counted in the source tree' };
  }
}

function proofLedger(): { dir: string; records: { name: string; at: string }[] } | null {
  const dir = process.env.YMIR_PROOFS_DIR || join(process.env.XDG_STATE_HOME || join(homedir(), '.local/state'), 'ymir/proofs');
  if (!existsSync(dir)) return null;
  const records = readdirSync(dir)
    .map((name) => ({ name, at: statSync(join(dir, name)).mtime.toISOString() }))
    .sort((a, b) => b.at.localeCompare(a.at))
    .slice(0, 5);
  return { dir, records };
}

async function view(ctx: HouseCtx) {
  return memo('update', 60_000, async () => {
    const st = await run(['bash', door(ctx, 'bin/engine/release.sh'), 'status'], { cwd: ctx.root, timeoutMs: 20_000, env: { YMIR_HOME: ctx.home } });
    const release = parseReleaseStatus(st.out);
    let flippedAt: string | null = null;
    if (release.current) {
      const link = join(dirname(dirname(release.current)), 'current');
      try { flippedAt = lstatSync(link).mtime.toISOString(); } catch { /* no link: an adopted pin */ }
    }
    const sha = release.current ? basename(release.current) : null;
    const busy = await run(['pgrep', '-af', 'release\\.sh (build|prove)'], { cwd: ctx.root, timeoutMs: 5_000 });
    const building = busy.out.split('\n').filter((l) => l.trim() && !l.includes('pgrep')).map((l) => l.replace(/^\d+\s+/, '').slice(0, 160));
    const ticks = parseTicks(tail(join(ctx.home, 'state/groa-agent.log'), 600_000)).slice(-10);
    const timed = ticks.filter((t) => t.seconds !== null);
    const last = ticks[ticks.length - 1] ?? null;
    const lastWithSteps = [...ticks].reverse().find((t) => t.steps.length) ?? null;
    return {
      doc: 'docs/features/the-house-library-doors.md',
      release: { ...release, sha, flippedAt, error: st.code === 0 ? null : (st.err || st.out).trim().slice(0, 200) },
      proving: {
        now: building,
        unproved: release.kept.filter((k) => !k.proved).map((k) => k.sha),
        ledger: proofLedger(),
      },
      behind: await behind(ctx, sha),
      groa: {
        log: join(ctx.home, 'state/groa-agent.log'),
        last,
        ticks: ticks.map(({ steps: _s, ...t }) => t),
        steps: lastWithSteps ? { tick: lastWithSteps.start, steps: lastWithSteps.steps } : null,
        cost: timed.length
          ? { ticks: timed.length, meanSeconds: Math.round(timed.reduce((a, t) => a + (t.seconds ?? 0), 0) / timed.length), lastSeconds: last?.seconds ?? null }
          : null,
      },
    };
  });
}

export const room: Room = {
  id: 'update',
  label: 'Gróa',
  deck: 'Gróa’s update loop, read-only: what is proved, the last flip, how far behind, what it costs',
  routes: [
    { method: 'GET', path: '/api/house/update', does: 'the release and its last flip, what is being proved, how far behind main, Gróa’s ticks and their cost' },
  ],
  async handle(sub, req, _url, ctx) {
    if (req.method !== 'GET') return json({ error: 'Gróa’s record is read-only here' }, 405);
    if (sub !== '' && sub !== '/') return null;
    return json(await view(ctx));
  },
};
