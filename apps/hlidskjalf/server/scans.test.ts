// scans.test.ts — the Scans door runs the scan script, keeps a reading five minutes, and says when it is down.
import { describe, expect, test } from 'bun:test';
import { createScansHandler, type ScanRunner } from './scans.ts';

function rig(answers: Array<{ code: number; out: string; err?: string }>) {
  const calls: string[][] = [];
  let t = 1_000_000;
  const run: ScanRunner = async (cmd) => {
    calls.push(cmd);
    const a = answers[Math.min(calls.length - 1, answers.length - 1)];
    return { code: a.code, out: a.out, err: a.err ?? '' };
  };
  const handle = createScansHandler({ root: '/r', run, now: () => t });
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
