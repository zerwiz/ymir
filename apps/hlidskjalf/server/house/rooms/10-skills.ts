/* The Skills room — list, inspect, edit, install and remove skills, over the shelves that exist.
 *
 * ONE INDEX. The shelves and the index are the ones bin/agents/skill-index.sh walks and writes; this
 * room asks that resolver where they are (`--shelves`), reads the index it wrote, and after every change
 * asks it to write the index again. It never keeps a list of its own.
 *
 *   GET  /api/house/skills                  every indexed skill, the shelves, the index's age
 *   GET  /api/house/skills/one?shelf=&path= one skill: its SKILL.md, its files, whether it can be edited
 *   POST /api/house/skills/check            run skill-index.sh --check (is the index fresh and whole?)
 *   POST /api/house/skills/reindex          write the index again
 *   POST /api/house/skills/save             {shelf, path, body}            write one SKILL.md
 *   POST /api/house/skills/install          {url, name?, branch?}          a skill pack, by the vendor road
 *                                           {name, description, body?}    a new skill on the home shelf
 *   POST /api/house/skills/remove           {shelf, path}                  retire a home skill; move a machine one aside
 *   POST /api/house/skills/restore          {folder}                       take a retired home skill back
 *
 * Who may change what:
 *   ships  the repo's shelf (the pin). Read-only here: a shipped skill changes by pull request.
 *   home   the operator's home. Written, then shipped through bin/vault/home-sync.sh (named paths).
 *   local, box, pi   this machine only. Written in place; nothing to ship. A link resolves to where it
 *          points, and the rule of THAT place applies (a pi link into the home is a home skill).
 */
import { existsSync, lstatSync, mkdirSync, readdirSync, realpathSync, renameSync, statSync, writeFileSync } from 'node:fs';
import { basename, dirname, join, relative, resolve, sep } from 'node:path';
import { body, door, homeShip, json, ownWindowOnly, readText, run, unquote, type HouseCtx, type Room } from '../lib.ts';

export type ShelfId = 'ships' | 'local' | 'home' | 'box' | 'pi';
export const SHELF_IDS: ShelfId[] = ['ships', 'local', 'home', 'box', 'pi'];

export interface Shelves {
  roots: Record<ShelfId, string>;
  index: string;
}

export interface IndexedSkill {
  name: string;
  shelf: ShelfId;
  pack: string;
  path: string;
  description: string;
}

/** Where the shelves are, from the one resolver. The answer is a fact of the machine and the home, so it
 * is remembered for five minutes per (root, home): a busy seat must not spawn the resolver on every read. */
const SHELVES_TTL_MS = 5 * 60_000;
const shelvesMemo = new Map<string, { at: number; value: Shelves }>();

export async function shelves(ctx: HouseCtx): Promise<Shelves> {
  const key = `${ctx.root}\0${ctx.home}\0${process.env.HOME ?? ''}`;
  const hit = shelvesMemo.get(key);
  if (hit && Date.now() - hit.at < SHELVES_TTL_MS) return hit.value;
  const value = await resolveShelves(ctx);
  shelvesMemo.set(key, { at: Date.now(), value });
  return value;
}

async function resolveShelves(ctx: HouseCtx): Promise<Shelves> {
  const r = await run(['bash', door(ctx, 'bin/agents/skill-index.sh'), '--shelves'], {
    cwd: ctx.root,
    timeoutMs: 15_000,
    env: { YMIR_HOME: ctx.home },
  });
  if (r.code !== 0) throw new Error(`skill-index.sh --shelves failed: ${(r.err || r.out).trim().slice(0, 200)}`);
  return parseShelves(r.out);
}

export function parseShelves(text: string): Shelves {
  const roots = {} as Record<ShelfId, string>;
  let index = '';
  for (const line of text.split('\n')) {
    const [id, ...rest] = line.split('\t');
    const path = rest.join('\t').trim();
    if (!id || !path) continue;
    if (id === 'index') index = path;
    else if ((SHELF_IDS as string[]).includes(id)) roots[id as ShelfId] = path;
  }
  for (const id of SHELF_IDS) if (!roots[id]) throw new Error(`the resolver named no ${id} shelf`);
  if (!index) throw new Error('the resolver named no index');
  return { roots, index };
}

/** Read the generated index (bin/agents/skill-index.sh writes one fixed shape). */
export function parseIndex(text: string): { generated: string; total: number; skills: IndexedSkill[] } {
  const skills: IndexedSkill[] = [];
  let generated = '';
  let total = 0;
  let cur: Partial<IndexedSkill> | null = null;
  const push = () => {
    if (cur?.name && cur.shelf && cur.path) skills.push({ pack: '', description: '', ...cur } as IndexedSkill);
  };
  for (const line of text.split('\n')) {
    let m = line.match(/^generated:\s*(.+)$/);
    if (m) { generated = unquote(m[1]); continue; }
    m = line.match(/^total:\s*(\d+)/);
    if (m) { total = Number(m[1]); continue; }
    m = line.match(/^  - name:\s*(.*)$/);
    if (m) { push(); cur = { name: unquote(m[1]) }; continue; }
    if (!cur) continue;
    m = line.match(/^    (shelf|pack|path|description):\s*(.*)$/);
    if (m) (cur as Record<string, string>)[m[1]] = unquote(m[2]);
  }
  push();
  return { generated, total: total || skills.length, skills };
}

export type Owner = 'ships' | 'home' | 'machine' | 'readonly';

function inside(child: string, parent: string): boolean {
  const rel = relative(parent, child);
  return rel === '' || (!rel.startsWith('..') && !rel.startsWith(sep) && rel !== '..');
}

function real(p: string): string {
  try {
    return realpathSync(p);
  } catch {
    return resolve(p);
  }
}

/** Who owns a skill file, by where it REALLY lives (a link carries the rule of the place it points to). */
export function ownerOf(file: string, sh: Shelves, home: string): Owner {
  const r = real(file);
  if (inside(r, real(sh.roots.ships))) return 'ships';
  if (inside(r, real(home))) return 'home';
  try {
    const dir = dirname(r);
    const st = statSync(dir);
    // A file this user cannot write (a system shelf under /usr) is read-only, whoever links to it.
    if (typeof process.getuid === 'function' && st.uid !== process.getuid()) return 'readonly';
  } catch {
    return 'readonly';
  }
  return 'machine';
}

/** The absolute SKILL.md for a {shelf, path}, refused if it would leave the shelf. */
export function skillFile(sh: Shelves, shelf: string, path: string): string {
  if (!(SHELF_IDS as string[]).includes(shelf)) throw new Error(`no shelf ${shelf}`);
  const root = sh.roots[shelf as ShelfId];
  const abs = resolve(root, path);
  if (!inside(abs, resolve(root)) || abs === resolve(root)) throw new Error('that path leaves its shelf');
  if (basename(abs).toLowerCase() !== 'skill.md') throw new Error('a skill is edited through its SKILL.md');
  return abs;
}

function listFiles(dir: string, max = 200): string[] {
  const out: string[] = [];
  const walk = (d: string) => {
    if (out.length >= max) return;
    let names: string[] = [];
    try { names = readdirSync(d).sort(); } catch { return; }
    for (const n of names) {
      if (out.length >= max) return;
      if (n === '.git' || n === 'node_modules') continue;
      const p = join(d, n);
      let st;
      try { st = statSync(p); } catch { continue; }
      if (st.isDirectory()) walk(p);
      else out.push(relative(dir, p));
    }
  };
  walk(dir);
  return out;
}

/** The frontmatter fields a person must not lose: a skill with no description is unfindable. */
export function frontmatterProblems(text: string): string[] {
  const m = text.match(/^---\n([\s\S]*?)\n---/);
  if (!m) return ['no front matter (--- name: … description: … ---): the finder cannot find this skill'];
  const out: string[] = [];
  if (!/^name:\s*\S/m.test(m[1])) out.push('the front matter has no name:');
  if (!/^description:\s*\S/m.test(m[1])) out.push('the front matter has no description: — the finder cannot find this skill');
  return out;
}

export const SKILL_NAME = /^[a-z0-9][a-z0-9-]{1,62}$/;
const GIT_URL = /^(https:\/\/[A-Za-z0-9.-]+\/[A-Za-z0-9._\/-]+?)(\.git)?\/?$/;

/** A vendor pack's name from its URL: owner-repo, lower case. */
export function packName(url: string): string {
  const m = url.match(GIT_URL);
  if (!m) return '';
  const parts = m[1].split('/').filter(Boolean);
  const [owner, repo] = parts.slice(-2);
  return `${owner}-${repo}`.toLowerCase().replace(/[^a-z0-9-]+/g, '-').replace(/^-+|-+$/g, '');
}

/* ---- the index's freshness: --check walks every shelf (≈15 s on a busy seat), so it is remembered ---- */
let lastCheck: { at: string; ok: boolean; said: string } | null = null;

async function check(ctx: HouseCtx) {
  const r = await run(['bash', door(ctx, 'bin/agents/skill-index.sh'), '--check'], {
    cwd: ctx.root, timeoutMs: 90_000, env: { YMIR_HOME: ctx.home },
  });
  lastCheck = { at: new Date().toISOString(), ok: r.code === 0, said: (r.out + r.err).trim().slice(0, 1200) };
  return lastCheck;
}

async function reindex(ctx: HouseCtx) {
  const r = await run(['bash', door(ctx, 'bin/agents/skill-index.sh')], {
    cwd: ctx.root, timeoutMs: 120_000, env: { YMIR_HOME: ctx.home },
  });
  if (r.code === 0) lastCheck = { at: new Date().toISOString(), ok: true, said: 'index written' };
  return { ok: r.code === 0, said: (r.out + r.err).trim().slice(-600) };
}

function relHome(ctx: HouseCtx, abs: string): string {
  return relative(real(ctx.home), real(abs));
}

/* ---- the routes ---------------------------------------------------------------------------------- */

async function list(ctx: HouseCtx) {
  const sh = await shelves(ctx);
  const idx = parseIndex(readText(sh.index));
  const skills = idx.skills.map((s) => {
    const file = join(sh.roots[s.shelf] ?? '', s.path);
    const owner = existsSync(file) ? ownerOf(file, sh, ctx.home) : 'readonly';
    return { ...s, owner, editable: owner === 'home' || owner === 'machine', present: existsSync(file) };
  });
  const counts = Object.fromEntries(SHELF_IDS.map((id) => [id, skills.filter((s) => s.shelf === id).length]));
  return {
    doc: 'docs/features/the-house-skills.md',
    index: { path: sh.index, generated: idx.generated, total: idx.total, check: lastCheck },
    shelves: SHELF_IDS.map((id) => ({ id, root: sh.roots[id], count: counts[id], present: existsSync(sh.roots[id]) })),
    skills,
    retired: readRetired(sh),
  };
}

async function one(ctx: HouseCtx, shelf: string, path: string) {
  const sh = await shelves(ctx);
  const file = skillFile(sh, shelf, path);
  if (!existsSync(file)) return { error: 'that skill is not on its shelf any more — reindex' };
  const dir = dirname(file);
  const owner = ownerOf(file, sh, ctx.home);
  const source = readText(join(packRoot(sh, shelf, path) ?? dir, '.source'));
  return {
    shelf,
    path,
    file,
    real: real(file),
    link: lstatSync(file).isSymbolicLink() || real(file) !== resolve(file),
    owner,
    editable: owner === 'home' || owner === 'machine',
    why: owner === 'ships'
      ? 'a shipped skill lives in the repo: it changes by pull request, never from here'
      : owner === 'readonly' ? 'this file belongs to another user (a system shelf); it is read-only here' : '',
    body: readText(file),
    files: listFiles(dir),
    vendor: source ? source.split('\n').filter((l) => /^[a-z_]+:/.test(l)).slice(0, 12) : [],
  };
}

/** A synced vendor pack's root, when the skill sits in one (home shelf, vendor/<pack>/…). */
function packRoot(sh: Shelves, shelf: string, path: string): string | null {
  if (shelf !== 'home') return null;
  const parts = path.split('/');
  if (parts[0] !== 'vendor' || parts.length < 3) return null;
  return join(sh.roots.home, 'vendor', parts[1]);
}

async function save(ctx: HouseCtx, b: { shelf?: string; path?: string; body?: string }) {
  const sh = await shelves(ctx);
  const file = skillFile(sh, String(b.shelf ?? ''), String(b.path ?? ''));
  if (!existsSync(file)) return json({ ok: false, error: 'that skill is not on its shelf — reindex' }, 404);
  const text = String(b.body ?? '');
  if (!text.trim()) return json({ ok: false, error: 'an empty skill is not saved; remove it instead' }, 400);
  const owner = ownerOf(file, sh, ctx.home);
  if (owner === 'ships') return json({ ok: false, error: 'a shipped skill changes by pull request, never from here' }, 409);
  if (owner === 'readonly') return json({ ok: false, error: 'this file belongs to another user; it is read-only here' }, 409);
  if (packRoot(sh, String(b.shelf), String(b.path))) {
    return json({ ok: false, error: 'a synced vendor pack is never edited in place: the next sync would undo it. Fix it upstream.' }, 409);
  }
  const target = real(file);
  writeFileSync(target, text.endsWith('\n') ? text : `${text}\n`);
  const warnings = frontmatterProblems(text);
  const idx = await reindex(ctx);
  const shipped = owner === 'home' ? await homeShip(ctx, `skills: edit ${relHome(ctx, target)} (House gate)`, [relHome(ctx, target)]) : null;
  return json({ ok: true, file: target, owner, warnings, index: idx, shipped });
}

/** A pack by the vendor road, or a new home skill. The Plugins room installs skill packs through here. */
export async function install(ctx: HouseCtx, b: { url?: string; name?: string; branch?: string; description?: string; body?: string }) {
  const sh = await shelves(ctx);
  if (b.url) {
    const url = String(b.url).trim();
    if (!GIT_URL.test(url)) return json({ ok: false, error: 'a pack is installed from an https git URL (https://host/owner/repo)' }, 400);
    const name = b.name ? String(b.name).trim() : packName(url);
    if (!SKILL_NAME.test(name)) return json({ ok: false, error: `a pack name is lower case, digits and dashes: ${name || '(empty)'}` }, 400);
    const branch = String(b.branch ?? 'main').trim() || 'main';
    if (!/^[A-Za-z0-9._\/-]{1,100}$/.test(branch)) return json({ ok: false, error: 'that branch name is refused' }, 400);
    const dir = join(sh.roots.home, 'vendor', name);
    if (existsSync(join(dir, '.source'))) return json({ ok: false, error: `the pack ${name} is installed already — it is kept current by its sync` }, 409);
    mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, '.source'), `# vendor provenance — synced, never absorbed.\nname: ${name}\nurl: ${url}\nbranch: ${branch}\ncommit: \nlicense: \nlicense_file: \nlayout: \n`);
    const r = await run(['bash', door(ctx, 'bin/agents/skill-vendor-sync.sh'), name], {
      cwd: ctx.root, timeoutMs: 180_000, env: { YMIR_HOME: ctx.home },
    });
    const source = readText(join(dir, '.source'));
    const commit = source.match(/^commit:\s*(\S+)/m)?.[1] ?? '';
    if (!commit) {
      // The sync did not land: take the empty pack back off the shelf so nothing half-installed is indexed.
      try {
        const kept = join(process.env.XDG_DATA_HOME ?? join(process.env.HOME ?? '', '.local/share'), 'ymir', 'skills-removed', `${stamp()}-${name}-failed`);
        mkdirSync(dirname(kept), { recursive: true });
        renameSync(dir, kept);
      } catch { /* left as it is, and said */ }
      return json({ ok: false, error: `the pack did not sync: ${(r.out + r.err).trim().slice(-300) || 'no answer'}` }, 502);
    }
    const count = Number(source.match(/^skills:\s*(\d+)/m)?.[1] ?? 0);
    const idx = await reindex(ctx);
    const shipped = await homeShip(ctx, `skills: install the ${name} pack (House gate)`, [relHome(ctx, dir)]);
    return json({ ok: true, kind: 'pack', name, commit, skills: count, index: idx, shipped });
  }
  const name = String(b.name ?? '').trim();
  if (!SKILL_NAME.test(name)) return json({ ok: false, error: 'a skill name is lower case, digits and dashes (2–63)' }, 400);
  const description = String(b.description ?? '').replace(/\s+/g, ' ').trim();
  if (description.length < 12) return json({ ok: false, error: 'a skill needs a description a finder can match (12 characters or more)' }, 400);
  const dir = join(sh.roots.home, name);
  if (existsSync(dir)) return json({ ok: false, error: `${name} is on the home shelf already` }, 409);
  const text = String(b.body ?? '').trim() || `# ${name}\n\nWhat this skill does, step by step.\n`;
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, 'SKILL.md'), `---\nname: ${name}\ndescription: ${JSON.stringify(description)}\n---\n\n${text}\n`);
  const idx = await reindex(ctx);
  const shipped = await homeShip(ctx, `skills: add ${name} to the home shelf (House gate)`, [relHome(ctx, dir)]);
  return json({ ok: true, kind: 'skill', name, path: `${name}/SKILL.md`, index: idx, shipped });
}

function stamp(): string {
  return new Date().toISOString().replace(/[-:]/g, '').replace(/\..+$/, '');
}

async function remove(ctx: HouseCtx, b: { shelf?: string; path?: string }) {
  const sh = await shelves(ctx);
  const shelf = String(b.shelf ?? '');
  const path = String(b.path ?? '');
  const file = skillFile(sh, shelf, path);
  if (!existsSync(file)) return json({ ok: false, error: 'that skill is not on its shelf — reindex' }, 404);
  const owner = ownerOf(file, sh, ctx.home);
  if (owner === 'ships') return json({ ok: false, error: 'a shipped skill leaves the repo by pull request, never from here' }, 409);
  if (owner === 'readonly') return json({ ok: false, error: 'this file belongs to another user; it is read-only here' }, 409);
  if (shelf === 'home') {
    // The home shelf: RETIRED, never moved. The home's door carries writes and appends only and never
    // deletes a tracked file (Rule 11), so the skill's folder (a synced pack goes whole) is written into
    // the shelf's retire list, which bin/agents/skill-index.sh and skill-find.sh honour. Restore takes it out.
    const folder = packRoot(sh, shelf, path) ? path.split('/').slice(0, 2).join('/') : dirname(path);
    if (!folder || folder === '.') return json({ ok: false, error: 'a skill at the shelf root cannot be retired alone' }, 409);
    const list = readRetired(sh);
    if (!list.includes(folder)) writeRetired(sh, [...list, folder], `retired ${folder}`);
    const idx = await reindex(ctx);
    const shipped = await homeShip(ctx, `skills: retire ${folder} from the home shelf (House gate)`, [relHome(ctx, retiredFile(sh))]);
    return json({ ok: true, retired: folder, kept: join(sh.roots.home, folder), index: idx, shipped });
  }
  // What is moved: a synced pack goes whole (a single skill would come back on the next sync);
  // a link on a machine shelf is the link itself; otherwise the skill's own folder.
  const pack = packRoot(sh, shelf, path);
  const shelfRoot = resolve(sh.roots[shelf as ShelfId]);
  let target = pack ?? dirname(file);
  if (!pack) {
    // A skill folder that is a link (pi and box shelves are made of links) is unlinked, never followed.
    let d = dirname(resolve(shelfRoot, path));
    while (d !== shelfRoot && inside(d, shelfRoot)) {
      if (lstatSync(d).isSymbolicLink()) { target = d; break; }
      d = dirname(d);
    }
    if (target === dirname(file)) target = dirname(resolve(shelfRoot, path));
  }
  if (resolve(target) === shelfRoot) return json({ ok: false, error: 'a skill at the shelf root cannot be moved alone' }, 409);
  // A machine skill (or a link on a machine shelf) is moved aside, never deleted, into this machine's data
  // folder. That place is not a shelf, so the index never sees it again; a link's target is never touched.
  const keptRoot = join(process.env.XDG_DATA_HOME ?? join(process.env.HOME ?? '', '.local/share'), 'ymir', 'skills-removed');
  const keptAbs = resolve(keptRoot, shelf, `${stamp()}-${basename(target)}`);
  mkdirSync(dirname(keptAbs), { recursive: true });
  renameSync(target, keptAbs);
  const idx = await reindex(ctx);
  return json({ ok: true, moved: target, kept: keptAbs, index: idx, shipped: null });
}

/* ---- the home shelf's retire list (one folder per line; bin/agents/skill-index.sh reads it) ---------- */
function retiredFile(sh: Shelves): string {
  return join(sh.roots.home, '.retired');
}

export function parseRetired(text: string): string[] {
  return text.split('\n').map((l) => l.replace(/#.*$/, '').trim().replace(/\/+$/, '')).filter(Boolean);
}

function readRetired(sh: Shelves): string[] {
  return parseRetired(readText(retiredFile(sh)));
}

function writeRetired(sh: Shelves, folders: string[], why: string) {
  const head = '# Skills retired from the home shelf: one folder per line, relative to this shelf.\n' +
    '# bin/agents/skill-index.sh leaves them out of the index; the files stay. Written by the House gate.\n';
  writeFileSync(retiredFile(sh), `${head}${folders.map((f) => `${f}\n`).join('')}`);
  void why;
}

async function restore(ctx: HouseCtx, b: { folder?: string }) {
  const sh = await shelves(ctx);
  const folder = String(b.folder ?? '').trim().replace(/\/+$/, '');
  const list = readRetired(sh);
  if (!list.includes(folder)) return json({ ok: false, error: `${folder || '(nothing)'} is not retired` }, 404);
  writeRetired(sh, list.filter((f) => f !== folder), `restored ${folder}`);
  const idx = await reindex(ctx);
  const shipped = await homeShip(ctx, `skills: restore ${folder} to the home shelf (House gate)`, [relHome(ctx, retiredFile(sh))]);
  return json({ ok: true, restored: folder, index: idx, shipped });
}

export const room: Room = {
  id: 'skills',
  label: 'Skills',
  deck: 'Every skill on every shelf · inspect · edit · install · remove',
  routes: [
    { method: 'GET', path: '/api/house/skills', does: 'every indexed skill, the shelves and the index age' },
    { method: 'GET', path: '/api/house/skills/one?shelf=&path=', does: 'one skill: SKILL.md, files, owner, editable' },
    { method: 'POST', path: '/api/house/skills/check', does: 'skill-index.sh --check' },
    { method: 'POST', path: '/api/house/skills/reindex', does: 'write the index again' },
    { method: 'POST', path: '/api/house/skills/save', does: '{shelf, path, body} write one SKILL.md' },
    { method: 'POST', path: '/api/house/skills/install', does: '{url} a pack by the vendor road, or {name, description, body} a new home skill' },
    { method: 'POST', path: '/api/house/skills/remove', does: '{shelf, path} a home skill is retired (the shelf\'s .retired list); a machine skill or link is moved aside, kept' },
    { method: 'POST', path: '/api/house/skills/restore', does: '{folder} take a retired home skill back into the index' },
  ],
  async handle(sub, req, url, ctx) {
    if (req.method === 'GET') {
      if (sub === '' || sub === '/') return json(await list(ctx));
      if (sub === '/one') return json(await one(ctx, url.searchParams.get('shelf') ?? '', url.searchParams.get('path') ?? ''));
      return null;
    }
    if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405);
    const refusal = ownWindowOnly(req, ctx.peer);
    if (refusal) return refusal;
    if (sub === '/check') return json(await check(ctx));
    if (sub === '/reindex') return json(await reindex(ctx));
    if (sub === '/save') return save(ctx, await body(req));
    if (sub === '/install') return install(ctx, await body(req));
    if (sub === '/remove') return remove(ctx, await body(req));
    if (sub === '/restore') return restore(ctx, await body(req));
    return null;
  },
};
