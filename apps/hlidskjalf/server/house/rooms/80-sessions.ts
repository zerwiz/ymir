/* The session scanner's scores, read-only — a CARRIER over `ymir sessions serve` (PR #1029), for Bilskirnir's
 * Library (plan 259 §15.14).
 *
 * The scanner keeps every agent session's events and failures in the heart's Postgres; `score` gives each failure a
 * cause and a risk; `ymir sessions serve` answers them as JSON on LOOPBACK only (default port 27431,
 * $YMIR_SESSIONS_API_PORT). This room carries those answers through the gate and never re-reads the database: one
 * owner of the queries. Where the door is not serving (every seat but the one holding YMIR_SESSIONS_PG_URL), the
 * answer says so — `serving: false` and how to raise it — never an empty list that looks like "no failures".
 *
 *   GET /api/house/sessions                       is the door serving, where, and the routes
 *   GET /api/house/sessions/summary?days=30       calls, failures, the rate, per seat, the error kinds
 *   GET /api/house/sessions/failures?by=seat|project|tool|model|day&days=30
 *   GET /api/house/sessions/classes?days=30       the scores: each cause class, its failures, its mean risk, its ticket
 *   GET /api/house/sessions/lessons               the lessons written from the classes
 *   GET /api/house/sessions/<sid>/timeline?seat=  one session's events with each failure's cause and risk
 */
import { json, type HouseCtx, type Room } from '../lib.ts';

export const DEFAULT_PORT = 27431;

function port(): number {
  const p = Number(process.env.YMIR_SESSIONS_API_PORT || DEFAULT_PORT);
  return Number.isInteger(p) && p > 1023 && p < 65536 ? p : DEFAULT_PORT;
}

const SID = /^[A-Za-z0-9._:-]{1,128}$/;
const SEAT = /^[a-z0-9][a-z0-9_-]{0,63}$/;

/** The scanner's path for a sub-route, with only the parameters it knows; null when the route is not one of its. */
export function upstreamPath(sub: string, q: URLSearchParams): string | null {
  const parts = sub.split('/').filter(Boolean);
  const out = new URLSearchParams();
  const days = q.get('days');
  if (days !== null) {
    if (!/^\d{1,4}$/.test(days)) return null;
    out.set('days', days);
  }
  if (parts.length === 1 && ['summary', 'classes', 'lessons'].includes(parts[0])) {
    return `/sessions/${parts[0]}${out.size ? `?${out}` : ''}`;
  }
  if (parts.length === 1 && parts[0] === 'failures') {
    const by = q.get('by');
    if (by !== null) {
      if (!['seat', 'project', 'tool', 'model', 'day'].includes(by)) return null;
      out.set('by', by);
    }
    return `/sessions/failures${out.size ? `?${out}` : ''}`;
  }
  if (parts.length === 2 && parts[1] === 'timeline' && SID.test(parts[0])) {
    const seat = q.get('seat');
    if (seat !== null) {
      if (!SEAT.test(seat)) return null;
      out.set('seat', seat);
    }
    out.delete('days');
    return `/sessions/${encodeURIComponent(parts[0])}/timeline${out.size ? `?${out}` : ''}`;
  }
  return null;
}

const HOW = 'run `ymir sessions serve` on the seat that holds YMIR_SESSIONS_PG_URL (the heart); it listens on loopback only';

async function carry(path: string): Promise<Response> {
  const url = `http://127.0.0.1:${port()}${path}`;
  try {
    const r = await fetch(url, { signal: AbortSignal.timeout(15_000) });
    const text = await r.text();
    return new Response(text, { status: r.status, headers: { 'content-type': 'application/json', 'x-house-door': 'ymir sessions serve' } });
  } catch (e) {
    const timedOut = (e as Error).name === 'TimeoutError';
    return json({ serving: false, error: timedOut ? 'the session scanner did not answer within 15 s' : 'the session scanner is not serving on this seat', how: HOW }, 503);
  }
}

async function serving(): Promise<boolean> {
  try {
    await fetch(`http://127.0.0.1:${port()}/sessions/lessons`, { signal: AbortSignal.timeout(5_000) });
    return true; // it answered — a 503 from it means its database is down, and the route says so
  } catch {
    return false;
  }
}

export const room: Room = {
  id: 'sessions',
  label: 'Session scores',
  deck: 'The session scanner’s scores, carried read-only from `ymir sessions serve`',
  routes: [
    { method: 'GET', path: '/api/house/sessions', does: 'is the scanner’s door serving on this seat, on which port' },
    { method: 'GET', path: '/api/house/sessions/summary?days=', does: 'calls, failures, the rate, per seat, the error kinds' },
    { method: 'GET', path: '/api/house/sessions/failures?by=seat|project|tool|model|day&days=', does: 'failure rates grouped' },
    { method: 'GET', path: '/api/house/sessions/classes?days=', does: 'the scores: cause classes, failures, mean risk, ticket' },
    { method: 'GET', path: '/api/house/sessions/lessons', does: 'the lessons written from the classes' },
    { method: 'GET', path: '/api/house/sessions/<sid>/timeline?seat=', does: 'one session’s events with cause and risk' },
  ],
  async handle(sub, req, url, _ctx: HouseCtx) {
    if (req.method !== 'GET') return json({ error: 'the session scores are read-only' }, 405);
    if (sub === '' || sub === '/') {
      const up = await serving();
      return json({ doc: 'docs/features/the-house-library-doors.md', serving: up, port: port(), ...(up ? {} : { how: HOW }) });
    }
    const path = upstreamPath(sub, url.searchParams);
    if (!path) return json({ error: `no such session route, or a parameter it refuses: ${sub}` }, 404);
    return carry(path);
  },
};
