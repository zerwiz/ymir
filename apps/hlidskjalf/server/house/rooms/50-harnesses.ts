/* The Harnesses room — the harness CLIs on every seat (version, newest, the road each came by) and an update per
 * seat, through bin/seat/harness-cli.sh, which reads the harness descriptors (.agents/harnesses/*.yaml `cli:`) and
 * updates each CLI by the road that installed it (mise, npm, or the harness's own updater). Another seat is reached
 * over the fleet's road and answers with its own pinned copy of the door.
 *
 *   GET  /api/house/harnesses          every seat's answer (remembered five minutes; read in the background)
 *   POST /api/house/harnesses/refresh  read every seat again now
 *   POST /api/house/harnesses/update   {harness, seat}  update one harness on one seat
 */
import { body, door, json, ownWindowOnly, run, type HouseCtx, type Room } from '../lib.ts';

export interface HarnessRow {
  name: string;
  label: string;
  road: 'mise' | 'npm' | 'self' | 'absent';
  path: string;
  version: string;
  newest: string;
  update: string;
}

export interface SeatAnswer {
  seat: string;
  self: boolean;
  answer: { seat?: string; harnesses?: HarnessRow[]; error?: string };
}

export function parseSeats(text: string): SeatAnswer[] {
  try {
    const d = JSON.parse(text) as SeatAnswer[];
    return Array.isArray(d) ? d : [];
  } catch {
    return [];
  }
}

/** Whether a harness is behind: only when both versions are known and differ. Unknown is never "up to date". */
export function behind(h: Pick<HarnessRow, 'version' | 'newest'>): boolean | null {
  if (!h.version || !h.newest) return null;
  return h.version !== h.newest;
}

const NAME = /^[a-z0-9][a-z0-9_-]{0,31}$/;
const TTL_MS = 5 * 60_000;
let cache: { at: string; seats: SeatAnswer[]; error: string | null } | null = null;
let reading: Promise<void> | null = null;

function cli(ctx: HouseCtx) {
  return door(ctx, 'bin/seat/harness-cli.sh');
}

function read(ctx: HouseCtx): Promise<void> {
  reading ??= (async () => {
    try {
      const r = await run(['bash', cli(ctx), 'seats', '--json'], { cwd: ctx.root, timeoutMs: 240_000, env: { YMIR_HOME: ctx.home } });
      const seats = parseSeats(r.out.trim().split('\n').pop() ?? '');
      cache = { at: new Date().toISOString(), seats, error: seats.length ? null : (r.err || r.out).trim().slice(-300) || `exit ${r.code}` };
    } finally {
      reading = null;
    }
  })();
  return reading;
}

const updates = new Map<string, { at: string; ok: boolean; said: string[] }>();

export const room: Room = {
  id: 'harnesses',
  label: 'Harnesses',
  deck: 'The harness CLIs on every seat · version · newest · update by the road each came by',
  routes: [
    { method: 'GET', path: '/api/house/harnesses', does: 'every seat: each harness’s road, version and newest (unknown stays empty, never 0)' },
    { method: 'POST', path: '/api/house/harnesses/refresh', does: 'read every seat again now' },
    { method: 'POST', path: '/api/house/harnesses/update', does: '{harness, seat} bin/seat/harness-cli.sh update <harness> --seat <seat>' },
  ],
  async handle(sub, req, _url, ctx) {
    if (req.method === 'GET') {
      if (sub !== '' && sub !== '/') return null;
      if ((!cache || Date.now() - Date.parse(cache.at) > TTL_MS) && !reading) void read(ctx);
      return json({
        doc: 'docs/features/the-house-harnesses.md',
        reading: Boolean(reading),
        at: cache?.at ?? null,
        error: cache?.error ?? null,
        seats: cache?.seats ?? [],
        updates: Object.fromEntries(updates),
      });
    }
    if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405);
    const refusal = ownWindowOnly(req, ctx.peer);
    if (refusal) return refusal;
    if (sub === '/refresh') {
      await read(ctx);
      return json({ ok: true, at: cache?.at, seats: cache?.seats ?? [] });
    }
    if (sub === '/update') {
      const b = await body<{ harness?: string; seat?: string }>(req);
      const harness = String(b.harness ?? '');
      const seat = String(b.seat ?? '');
      if (!NAME.test(harness) || !NAME.test(seat)) return json({ ok: false, error: 'say which harness and which seat, by their names' }, 400);
      const r = await run(['bash', cli(ctx), 'update', harness, '--seat', seat], {
        cwd: ctx.root, timeoutMs: 660_000, env: { YMIR_HOME: ctx.home },
      });
      const said = (r.out + r.err).trim().split('\n').filter(Boolean).slice(-8);
      updates.set(`${seat}/${harness}`, { at: new Date().toISOString(), ok: r.code === 0, said });
      // Read the seats again before answering, so the page that asked shows the version the update left.
      await read(ctx);
      return r.code === 0 ? json({ ok: true, said }) : json({ ok: false, error: said.slice(-1)[0] ?? `exit ${r.code}`, said }, 502);
    }
    return null;
  },
};
