// scans.test.ts — the Scans door runs the scan script, keeps a reading five minutes, and says when it is down.
import { describe, expect, test } from 'bun:test';
import { createScansHandler, type ScanRunner } from './scans.ts';

function rig(answers: Array<{ code: number; out: string; err?: string }>, guard?: (req: Request) => Response | null) {
  const calls: string[][] = [];
  let t = 1_000_000;
  const run: ScanRunner = async (cmd) => {
    calls.push(cmd);
    const a = answers[Math.min(calls.length - 1, answers.length - 1)];
    return { code: a.code, out: a.out, err: a.err ?? '' };
  };
  const handle = createScansHandler({ root: '/r', run, now: () => t, guard });
  return { calls, handle, tick: (ms: number) => { t += ms; } };
}
const doc = (n: number) => JSON.stringify({ scan: 'security', seat: 's', measured_at: 'x', sources: [], findings: Array(n).fill({ severity: 'HIGH' }) });
const get = (h: ReturnType<typeof rig>['handle'], q = '') => h(new Request(`http://127.0.0.1/api/scans/security${q}`));

describe('the scans door', () => {
  test('runs the security view with --json, and --fleet only when asked', async () => {
    const r = rig([{ code: 1, out: doc(1) }]);
    const res = await get(r.handle);
    expect(res?.status).toBe(200);
    expect(r.calls[0]).toEqual(['python3', '/r/bin/ward/security-view.py', 'read', '--json']);
    await get(r.handle, '?fleet=1');
    expect(r.calls[1].at(-1)).toBe('--fleet');
  });

  test('keeps a reading five minutes, measures again when told or when it is old', async () => {
    const r = rig([{ code: 0, out: doc(1) }, { code: 0, out: doc(2) }, { code: 0, out: doc(3) }]);
    await get(r.handle);
    r.tick(60_000);
    const kept = await (await get(r.handle))!.json();
    expect(r.calls.length).toBe(1);
    expect(kept.kept_s).toBe(60);
    const fresh = await (await get(r.handle, '?fresh=1'))!.json();
    expect(fresh.findings.length).toBe(2);
    r.tick(6 * 60_000);
    const old = await (await get(r.handle))!.json();
    expect(old.findings.length).toBe(3);
  });

  test('a script with no JSON is down and names the script, and is not kept', async () => {
    const r = rig([{ code: 127, out: '', err: 'no python' }, { code: 0, out: doc(0) }]);
    const down = await (await get(r.handle))!.json();
    expect(down.state).toBe('down');
    expect(down.why).toContain('bin/ward/security-view.py');
    const next = await (await get(r.handle))!.json();
    expect(next.state).toBeUndefined();
  });

  test('answers only its own paths, and only GET', async () => {
    const r = rig([{ code: 0, out: doc(0) }]);
    expect(await r.handle(new Request('http://127.0.0.1/api/scans/nope'))).toBeNull();
    expect(await r.handle(new Request('http://127.0.0.1/api/ward'))).toBeNull();
    const post = await r.handle(new Request('http://127.0.0.1/api/scans/security', { method: 'POST' }));
    expect(post?.status).toBe(405);
    expect(r.calls.length).toBe(0);
  });
});

const post = (h: ReturnType<typeof rig>['handle'], body: unknown) =>
  h(new Request('http://127.0.0.1/api/scans/loops/accept', { method: 'POST', body: JSON.stringify(body), headers: { 'content-type': 'application/json' } }));
const loops = (n: number) => JSON.stringify({ scan: 'loops', seat: 's', measured_at: 'x', sources: [], findings: [], proposals: Array(n).fill({ id: 'loop-a' }) });

describe('the loops door', () => {
  test('reads the loops scan', async () => {
    const r = rig([{ code: 0, out: loops(1) }]);
    const doc = await (await r.handle(new Request('http://127.0.0.1/api/scans/loops')))!.json();
    expect(r.calls[0]).toEqual(['python3', '/r/bin/records/loop-scan.py', 'read', '--json']);
    expect(doc.proposals.length).toBe(1);
  });

  test('accept runs only past the write ward, with a well-formed id', async () => {
    const refused = rig([{ code: 0, out: '{}' }], () => Response.json({ ok: false }, { status: 403 }));
    expect((await post(refused.handle, { id: 'loop-a' }))!.status).toBe(403);
    expect(refused.calls.length).toBe(0);
    const open = rig([{ code: 0, out: '{}' }], () => null);
    expect((await post(open.handle, { id: '../etc' }))!.status).toBe(400);
    expect((await post(open.handle, {}))!.status).toBe(400);
    expect(open.calls.length).toBe(0);
    const noWard = rig([{ code: 0, out: '{}' }]);
    expect((await post(noWard.handle, { id: 'loop-a' }))!.status).toBe(403);
  });

  test('a filed proposal answers 200 and drops the kept reading; a refusal answers 409', async () => {
    const r = rig([{ code: 0, out: loops(1) }, { code: 0, out: '{"ok":true,"paths":["bilskirnir/proposals/loop-a/room.yaml"]}' }, { code: 0, out: loops(0) }], () => null);
    await r.handle(new Request('http://127.0.0.1/api/scans/loops'));
    const filed = await post(r.handle, { id: 'loop-a' });
    expect(filed!.status).toBe(200);
    expect(r.calls[1]).toEqual(['python3', '/r/bin/records/loop-scan.py', 'accept', 'loop-a', '--json']);
    const after = await (await r.handle(new Request('http://127.0.0.1/api/scans/loops')))!.json();
    expect(after.proposals.length).toBe(0);
    const dup = rig([{ code: 3, out: '{"ok":false,"error":"already exists"}' }], () => null);
    expect((await post(dup.handle, { id: 'loop-a' }))!.status).toBe(409);
  });
});

describe('the malware door', () => {
  test('reads the malware check, read-only and GET only', async () => {
    const r = rig([{ code: 1, out: JSON.stringify({ scan: 'malware', seat: 's', measured_at: 'x', sources: [], findings: [] }) }]);
    const res = await r.handle(new Request('http://127.0.0.1/api/scans/malware'));
    expect(res?.status).toBe(200);
    expect(r.calls[0]).toEqual(['python3', '/r/bin/ward/malware-check.py', 'read', '--json']);
    expect((await r.handle(new Request('http://127.0.0.1/api/scans/malware', { method: 'POST' })))?.status).toBe(405);
  });
});
