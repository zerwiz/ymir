/* The two read-only Library doors (plan 259 §15.14): the session scores carried from a stand-in `ymir sessions serve`,
 * and Gróa's record read from a sample log and a sample `release.sh status`. Nothing here runs an update. */
import { afterAll, beforeAll, describe, expect, test } from 'bun:test';
import { parseReleaseStatus, parseTicks } from './rooms/85-update.ts';
import { room as sessions, upstreamPath } from './rooms/80-sessions.ts';
import type { HouseCtx } from './lib.ts';

const ctx: HouseCtx = { root: '/nowhere', home: '/nowhere', peer: '127.0.0.1' };
let stub: ReturnType<typeof Bun.serve>;
const seen: string[] = [];
const saved = process.env.YMIR_SESSIONS_API_PORT;

async function get(sub: string, q = '') {
  const url = new URL(`http://127.0.0.1:3889/api/house/sessions${sub}${q}`);
  const r = (await sessions.handle(sub, new Request(url), url, ctx))!;
  return { status: r.status, body: (await r.json()) as any };
}

beforeAll(() => {
  stub = Bun.serve({
    hostname: '127.0.0.1',
    port: 0,
    fetch(req) {
      const u = new URL(req.url);
      seen.push(u.pathname + u.search);
      if (u.pathname === '/sessions/classes') return Response.json({ days: 30, classes: [{ cause_class: 'wrong_path', failures: 4, risk: 0.42, seats: 2, ticket_id: null }] });
      return Response.json({ ok: true });
    },
  });
  process.env.YMIR_SESSIONS_API_PORT = String(stub.port);
});
afterAll(() => {
  stub.stop(true);
  if (saved === undefined) delete process.env.YMIR_SESSIONS_API_PORT; else process.env.YMIR_SESSIONS_API_PORT = saved;
});

describe('the session scores, carried', () => {
  test('only the scanner’s own routes and parameters pass', () => {
    expect(upstreamPath('/classes', new URLSearchParams('days=30'))).toBe('/sessions/classes?days=30');
    expect(upstreamPath('/failures', new URLSearchParams('by=tool&days=7'))).toBe('/sessions/failures?days=7&by=tool');
    expect(upstreamPath('/abc-123/timeline', new URLSearchParams('seat=heimdall'))).toBe('/sessions/abc-123/timeline?seat=heimdall');
    expect(upstreamPath('/failures', new URLSearchParams('by=password'))).toBeNull();
    expect(upstreamPath('/summary', new URLSearchParams('days=30;drop'))).toBeNull();
    expect(upstreamPath('/../../etc', new URLSearchParams())).toBeNull();
  });
  test('the scores come through as the scanner said them', async () => {
    const r = await get('/classes', '?days=30');
    expect(r.status).toBe(200);
    expect(r.body.classes[0]).toMatchObject({ cause_class: 'wrong_path', risk: 0.42 });
    expect(seen).toContain('/sessions/classes?days=30');
    expect((await get('')).body.serving).toBe(true);
  });
  test('a door that is not serving says so — never an empty list', async () => {
    process.env.YMIR_SESSIONS_API_PORT = '1'; // nothing listens there
    const r = await get('/summary');
    process.env.YMIR_SESSIONS_API_PORT = String(stub.port);
    expect(r.status).toBe(503);
    expect(r.body.serving).toBe(false);
    expect(r.body.how).toContain('ymir sessions serve');
  });
  test('the scores are read-only', async () => {
    const url = new URL('http://127.0.0.1:3889/api/house/sessions/summary');
    const r = await sessions.handle('/summary', new Request(url, { method: 'POST' }), url, ctx);
    expect(r!.status).toBe(405);
  });
});

describe('Gróa’s record', () => {
  const log = [
    '── 2026-12-10T04:11:20+02:00 tick · groa-update.sh in /r ─────',
    '2026-12-10 04:11 EET — step apps: ok in 3s',
    '2026-12-10 04:11 EET — step pin-deploy: ok in 25s',
    'GUARD: groa-update.sh exited 4 (cfa210a52 → 5f70d878f)',
    '── 2026-12-10T04:19:41+02:00 tick finished (rc 4) ─────',
    '── 2026-12-11T13:23:25+02:00 tick · groa-update.sh in /r ─────',
    '── 2026-12-11T13:23:36+02:00 tick finished (rc 128) ─────',
  ].join('\n');
  test('each tick: its seconds, its exit, the move it was making, its steps', () => {
    const t = parseTicks(log);
    expect(t).toHaveLength(2);
    expect(t[0]).toMatchObject({ seconds: 501, rc: 4, from: 'cfa210a52', to: '5f70d878f' });
    expect(t[0].steps).toEqual([{ label: 'apps', seconds: 3, ok: true }, { label: 'pin-deploy', seconds: 25, ok: true }]);
    expect(t[1]).toMatchObject({ seconds: 11, rc: 128, guard: null });
  });
  test('a tick cut off mid-run has no end and no seconds, never 0', () => {
    const t = parseTicks('── 2026-12-12T01:00:00+02:00 tick · groa-update.sh in /r ─────\n');
    expect(t[0]).toMatchObject({ end: null, seconds: null, rc: null });
  });
  test('the release status is read: current, previous, every kept release and its proof', () => {
    const r = parseReleaseStatus('release[1]{current,previous,pin}:\n  "/x/releases/abc","/x/releases/def","/home/p (link)"\nreleases:\n  abc proved\n  def adopted\n');
    expect(r).toEqual({ current: '/x/releases/abc', previous: '/x/releases/def', kept: [{ sha: 'abc', proved: true }, { sha: 'def', proved: false }] });
  });
});
