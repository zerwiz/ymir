// scans.ts — the Scans gate's door (plan 259 §15.8): views over what the house already measures.
//
// Every scan is a script under bin/ that answers one JSON document per seat (bin/ward/scanlib.py); this file only
// runs it, keeps the last reading for a few minutes, and says how old the reading is. It never measures by itself,
// and it never mends: the page shows each mend as a command for the operator to run.
//
//   GET /api/scans/security[?fleet=1][&fresh=1]   bin/ward/security-view.py read --json [--fleet]
//
// A reading is shared by every caller while it is fresh (five minutes); `fresh=1` measures again. A script that
// gives no JSON answers `{state: "down", why}` naming the script, never an empty list that reads as "nothing found".
import { join } from 'node:path';

export type ScanDoc = Record<string, unknown> & { scan?: string; measured_at?: string };
type Reading = { at: number; doc: ScanDoc };
export type ScanRunner = (cmd: string[], killAfterS: number) => Promise<{ code: number; out: string; err: string }>;

export const SCANS: Record<string, { script: string; args: string[]; killAfterS: number }> = {
  security: { script: 'bin/ward/security-view.py', args: ['read', '--json'], killAfterS: 150 },
};

const FRESH_MS = 5 * 60_000;

export function createScansHandler(opts: { root: string; run: ScanRunner; now?: () => number }) {
  const now = opts.now ?? Date.now;
  const kept = new Map<string, Reading>();
  const inflight = new Map<string, Promise<Reading>>();

  async function measure(name: string, fleet: boolean): Promise<Reading> {
    const scan = SCANS[name];
    const cmd = ['python3', join(opts.root, scan.script), ...scan.args, ...(fleet ? ['--fleet'] : [])];
    const r = await opts.run(cmd, fleet ? scan.killAfterS * 2 : scan.killAfterS);
    let doc: ScanDoc;
    try {
      doc = JSON.parse(r.out) as ScanDoc;
    } catch {
      doc = {
        scan: name, state: 'down', findings: [], sources: [],
        why: r.code === 124 ? `${scan.script} did not finish in time` : `${scan.script} gave no reading (exit ${r.code})${r.err ? `: ${r.err.slice(0, 200)}` : ''}`,
      };
    }
    return { at: now(), doc };
  }

  async function reading(name: string, fleet: boolean, fresh: boolean): Promise<Reading> {
    const key = `${name}:${fleet ? 'fleet' : 'seat'}`;
    const hit = kept.get(key);
    if (!fresh && hit && now() - hit.at < FRESH_MS) return hit;
    const running = inflight.get(key);
    if (running) return running;
    const p = measure(name, fleet).then((r) => {
      if (r.doc.state !== 'down') kept.set(key, r);
      inflight.delete(key);
      return r;
    }, (e) => { inflight.delete(key); throw e; });
    inflight.set(key, p);
    return p;
  }

  return async function handle(req: Request): Promise<Response | null> {
    const url = new URL(req.url);
    const m = url.pathname.match(/^\/api\/scans\/([a-z]+)$/);
    if (!m || !SCANS[m[1]]) return null;
    if (req.method !== 'GET') return Response.json({ error: 'method not allowed' }, { status: 405 });
    const r = await reading(m[1], url.searchParams.get('fleet') === '1', url.searchParams.get('fresh') === '1');
    return Response.json({ ...r.doc, kept_s: Math.max(0, Math.round((now() - r.at) / 1000)) });
  };
}
