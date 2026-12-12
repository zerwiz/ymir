/* /api/house — the House gate's router (plan 259 §15.9, track C).
 *
 * A ROOM IS A FILE. Every room lives in server/house/rooms/<id>.ts and is found by reading the
 * directory, never by a list in this file, so two branches that each add a room add two files and
 * git merges them without a word (the same shape as bin/gates/checks.d/, docs/features/adding-a-gate.md).
 *
 *   GET /api/house              every room: id, label, deck and its routes (the JSON contract that
 *                               Bilskirnir, track B, and Landviði, plan 406, read)
 *   *   /api/house/<room>[/…]   the room's own routes
 */
import { readdirSync } from 'node:fs';
import { join } from 'node:path';
import { homeRoot, json, type HouseCtx, type Room } from './lib.ts';

const ROOMS_DIR = join(import.meta.dir, 'rooms');

let loaded: Promise<Room[]> | null = null;

/** Every room under rooms/, in file-name order (a leading number orders them). */
export function loadRooms(dir = ROOMS_DIR): Promise<Room[]> {
  const files = readdirSync(dir).filter((f) => f.endsWith('.ts') && !f.endsWith('.test.ts')).sort();
  return Promise.all(
    files.map(async (f) => {
      const mod = (await import(join(dir, f))) as { room?: Room };
      if (!mod.room) throw new Error(`house room ${f} exports no \`room\``);
      return mod.room;
    }),
  );
}

function rooms(): Promise<Room[]> {
  loaded ??= loadRooms();
  return loaded;
}

/** Answer /api/house…, or null when the path is not the House's. */
export async function houseRoute(p: string, req: Request, url: URL, peer: string, root: string): Promise<Response | null> {
  if (p !== '/api/house' && !p.startsWith('/api/house/')) return null;
  const all = await rooms();
  if (p === '/api/house' || p === '/api/house/') {
    return json({
      doc: 'docs/features/the-house-gate.md',
      rooms: all.map((r) => ({ id: r.id, label: r.label, deck: r.deck, routes: r.routes })),
    });
  }
  const rest = p.slice('/api/house/'.length);
  const id = rest.split('/')[0];
  const room = all.find((r) => r.id === id);
  if (!room) return json({ error: `no room ${id} in the House` }, 404);
  const ctx: HouseCtx = { root, home: homeRoot(), peer };
  try {
    const sub = rest.slice(id.length); // '' or '/…'
    const answer = await room.handle(sub, req, url, ctx);
    return answer ?? json({ error: `no route ${p}` }, 404);
  } catch (e) {
    return json({ ok: false, error: String((e as Error).message ?? e).slice(0, 400) }, 500);
  }
}
