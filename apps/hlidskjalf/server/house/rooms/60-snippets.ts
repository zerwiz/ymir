/* The Snippets room — saved prompts, kept in the home and shared per Gimlé place.
 *
 * WHERE THEY LIVE. One Markdown file per snippet, in the home, one folder per place:
 *   $YMIR_HOME/hodd/snippets/<place folder>/<slug>.md      front matter: title, place, tags, author, updated
 * A place is a Gimlé place (a workspace/project) as the home's project registry names it
 * (hodd/identity/projects.yaml, every `place:`), never a second list; `mine` holds the operator's own.
 *
 * SHARED PER PLACE. The snippets of a place travel with the home (bin/vault/home-sync.sh ship, named paths), and the
 * JSON route below is what Bilskirnir (track B) and Landviði (plan 406) read to show a place's team its snippets.
 *
 * NOTHING IS DELETED. The home's door never deletes a tracked file (Rule 11): a snippet is retired by a
 * `retired: true` line in its own front matter, and restored by taking it out.
 *
 *   GET  /api/house/snippets            {places[], snippets[]} (retired ones marked)
 *   POST /api/house/snippets/save       {place, title, body, tags?, id?}   a new snippet, or an edit of `id`
 *   POST /api/house/snippets/retire     {id}
 *   POST /api/house/snippets/restore    {id}
 */
import { existsSync, mkdirSync, readdirSync, writeFileSync } from 'node:fs';
import { hostname } from 'node:os';
import { join, relative } from 'node:path';
import { body, homeShip, json, ownWindowOnly, readText, type HouseCtx, type Room } from '../lib.ts';

export const MINE = 'mine';

/** Letters that do not decompose into a base letter: the house's names are full of them. */
function ascii(text: string): string {
  return text
    .replace(/[ðÐ]/g, 'd').replace(/[þÞ]/g, 'th').replace(/[æÆ]/g, 'ae').replace(/[\u00f8\u00d8]/g, 'o').replace(/\u00df/g, 'ss')
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '');
}

export interface Snippet {
  id: string; // "<place folder>/<slug>"
  place: string;
  title: string;
  tags: string[];
  author: string;
  updated: string;
  retired: boolean;
  body: string;
}

/** A place's folder name: lower case, separators as dashes — "whynotproductions/Ymir" -> "whynotproductions--ymir". */
export function placeFolder(place: string): string {
  if (place === MINE) return MINE;
  return ascii(place)
    .toLowerCase()
    .replace(/\//g, '--')
    .replace(/[^a-z0-9-]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 80);
}

export function slug(title: string): string {
  return (
    ascii(title)
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/^-+|-+$/g, '')
      .slice(0, 60) || 'snippet'
  );
}

/** The places the home's project registry names (`place:` lines), without board URLs; `mine` first. */
export function registryPlaces(text: string): string[] {
  const out = new Set<string>();
  for (const line of text.split('\n')) {
    const m = line.match(/^\s*place:\s*(.+?)\s*$/);
    if (!m) continue;
    const v = m[1].replace(/^["']|["']$/g, '').replace(/\s*\(.*\)\s*$/, '').trim();
    // a Gimlé place is "<workspace>/<project>"; a board URL or another tool's board is not one
    if (!/^[^/\s"]+\/[^/"]+$/.test(v) || /^[a-z]+\.[a-z]+\//i.test(v)) continue;
    out.add(v);
  }
  return [MINE, ...[...out].sort((a, b) => a.localeCompare(b))];
}

export function parseSnippet(id: string, text: string): Snippet {
  const m = text.match(/^---\n([\s\S]*?)\n---\n?([\s\S]*)$/);
  const head = m ? m[1] : '';
  const rest = m ? m[2] : text;
  const field = (k: string) => {
    const f = head.match(new RegExp(`^${k}:\\s*(.*)$`, 'm'))?.[1]?.trim() ?? '';
    return f.startsWith('"') ? (() => { try { return JSON.parse(f) as string; } catch { return f; } })() : f;
  };
  const tags = field('tags').replace(/^\[|\]$/g, '').split(',').map((t) => t.trim().replace(/^["']|["']$/g, '')).filter(Boolean);
  return {
    id,
    place: field('place') || id.split('/')[0],
    title: field('title') || id.split('/').pop() || id,
    tags,
    author: field('author'),
    updated: field('updated'),
    retired: field('retired') === 'true',
    body: rest.replace(/^\n/, ''),
  };
}

export function renderSnippet(s: Omit<Snippet, 'id'>): string {
  const lines = [
    '---',
    `title: ${JSON.stringify(s.title)}`,
    `place: ${JSON.stringify(s.place)}`,
    `tags: [${s.tags.map((t) => JSON.stringify(t)).join(', ')}]`,
    `author: ${JSON.stringify(s.author)}`,
    `updated: ${JSON.stringify(s.updated)}`,
  ];
  if (s.retired) lines.push('retired: true');
  lines.push('---', '', s.body.trimEnd(), '');
  return lines.join('\n');
}

function root(ctx: HouseCtx): string {
  return join(ctx.home, 'hodd/snippets');
}

function fileOf(ctx: HouseCtx, id: string): string | null {
  if (!/^[a-z0-9-]{1,80}\/[a-z0-9-]{1,60}$/.test(id)) return null;
  return join(root(ctx), `${id}.md`);
}

function places(ctx: HouseCtx): string[] {
  return registryPlaces(readText(join(ctx.home, 'hodd/identity/projects.yaml')));
}

function all(ctx: HouseCtx): Snippet[] {
  const dir = root(ctx);
  if (!existsSync(dir)) return [];
  const out: Snippet[] = [];
  for (const folder of readdirSync(dir).sort()) {
    if (folder.startsWith('.')) continue;
    let files: string[] = [];
    try { files = readdirSync(join(dir, folder)); } catch { continue; }
    for (const f of files.filter((x) => x.endsWith('.md')).sort()) {
      const id = `${folder}/${f.replace(/\.md$/, '')}`;
      out.push(parseSnippet(id, readText(join(dir, folder, f))));
    }
  }
  return out.sort((a, b) => b.updated.localeCompare(a.updated));
}

function author(): string {
  return (process.env.YMIR_HOST || hostname().split('.')[0]).trim();
}

async function ship(ctx: HouseCtx, msg: string, file: string) {
  return homeShip(ctx, msg, [relative(ctx.home, file)]);
}

async function save(ctx: HouseCtx, b: { place?: string; title?: string; body?: string; tags?: string[] | string; id?: string }) {
  const title = String(b.title ?? '').replace(/\s+/g, ' ').trim();
  const text = String(b.body ?? '');
  if (!title) return json({ ok: false, error: 'a snippet needs a title' }, 400);
  if (!text.trim()) return json({ ok: false, error: 'a snippet needs its text' }, 400);
  if (text.length > 32 * 1024) return json({ ok: false, error: 'a snippet over 32 KB is refused; keep a document in the home instead' }, 413);
  const tags = (Array.isArray(b.tags) ? b.tags : String(b.tags ?? '').split(','))
    .map((t) => String(t).trim().toLowerCase()).filter((t) => /^[a-z0-9-]{1,30}$/.test(t)).slice(0, 8);
  let id = String(b.id ?? '');
  let place = String(b.place ?? MINE);
  if (id) {
    const file = fileOf(ctx, id);
    if (!file || !existsSync(file)) return json({ ok: false, error: 'that snippet is not in the home' }, 404);
    const cur = parseSnippet(id, readText(file));
    place = cur.place; // an edit keeps its place; moving is a new snippet
    writeFileSync(file, renderSnippet({ ...cur, title, tags, body: text, author: author(), updated: new Date().toISOString() }));
    const shipped = await ship(ctx, `snippets: edit ${id} (House gate)`, file);
    return json({ ok: true, id, shipped });
  }
  if (!places(ctx).includes(place)) return json({ ok: false, error: `${place} is not a place in the home's project registry` }, 400);
  const folder = placeFolder(place);
  let s = slug(title);
  for (let n = 2; existsSync(join(root(ctx), folder, `${s}.md`)); n++) s = `${slug(title).slice(0, 56)}-${n}`;
  id = `${folder}/${s}`;
  const file = join(root(ctx), folder, `${s}.md`);
  mkdirSync(join(root(ctx), folder), { recursive: true });
  writeFileSync(file, renderSnippet({ place, title, tags, body: text, author: author(), updated: new Date().toISOString(), retired: false }));
  const shipped = await ship(ctx, `snippets: add ${id} to ${place} (House gate)`, file);
  return json({ ok: true, id, shipped });
}

async function setRetired(ctx: HouseCtx, id: string, retired: boolean) {
  const file = fileOf(ctx, id);
  if (!file || !existsSync(file)) return json({ ok: false, error: 'that snippet is not in the home' }, 404);
  const cur = parseSnippet(id, readText(file));
  writeFileSync(file, renderSnippet({ ...cur, retired, updated: new Date().toISOString() }));
  const shipped = await ship(ctx, `snippets: ${retired ? 'retire' : 'restore'} ${id} (House gate)`, file);
  return json({ ok: true, id, retired, shipped });
}

export const room: Room = {
  id: 'snippets',
  label: 'Snippets',
  deck: 'Saved prompts in the home · shared per Gimlé place',
  routes: [
    { method: 'GET', path: '/api/house/snippets', does: 'the places (from the project registry) and every snippet, retired ones marked' },
    { method: 'POST', path: '/api/house/snippets/save', does: '{place, title, body, tags?, id?} add a snippet, or edit `id`' },
    { method: 'POST', path: '/api/house/snippets/retire', does: '{id} retire (a line in its front matter; nothing is deleted)' },
    { method: 'POST', path: '/api/house/snippets/restore', does: '{id} restore a retired snippet' },
  ],
  async handle(sub, req, _url, ctx) {
    if (req.method === 'GET') {
      if (sub !== '' && sub !== '/') return null;
      return json({ doc: 'docs/features/the-house-snippets.md', places: places(ctx), snippets: all(ctx) });
    }
    if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405);
    const refusal = ownWindowOnly(req, ctx.peer);
    if (refusal) return refusal;
    if (sub === '/save') return save(ctx, await body(req));
    if (sub === '/retire' || sub === '/restore') {
      const { id } = await body<{ id?: string }>(req);
      return setRetired(ctx, String(id ?? ''), sub === '/retire');
    }
    return null;
  },
};
