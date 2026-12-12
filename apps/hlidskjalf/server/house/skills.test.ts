/* The Skills room, against a scratch repo, a scratch HOME and a scratch home — never the operator's.
 * The real resolver (bin/agents/skill-index.sh) is copied into the scratch repo, so the room is tested
 * against the one index the house keeps, not a stand-in. */
import { afterAll, beforeAll, describe, expect, setDefaultTimeout, test } from 'bun:test';

// every action rewrites the index through the real resolver (a few seconds each on a busy seat)
setDefaultTimeout(60_000);
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { loadRooms } from './index.ts';
import { frontmatterProblems, packName, parseIndex, parseRetired, parseShelves, room } from './rooms/10-skills.ts';
import type { HouseCtx } from './lib.ts';

const REAL = resolve(import.meta.dir, '../../../..');
const TMP = mkdtempSync(join(tmpdir(), 'house-skills-'));
const REPO = join(TMP, 'repo');
const HOME = join(TMP, 'fakehome');
const YHOME = join(TMP, 'home');
const ctx: HouseCtx = { root: REPO, home: YHOME, peer: '127.0.0.1' };
const saved = { HOME: process.env.HOME, XDG: process.env.XDG_DATA_HOME, YH: process.env.YMIR_HOME, NS: process.env.HOUSE_NO_SHIP };

function skill(dir: string, name: string, desc: string) {
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, 'SKILL.md'), `---\nname: ${name}\ndescription: ${desc}\n---\n# ${name}\n`);
}

function post(sub: string, b: unknown, headers: Record<string, string> = {}) {
  const url = new URL(`http://127.0.0.1:3889/api/house/skills${sub}`);
  const req = new Request(url, {
    method: 'POST',
    headers: { origin: 'http://127.0.0.1:3889', 'content-type': 'application/json', ...headers },
    body: JSON.stringify(b),
  });
  return room.handle(sub, req, url, ctx);
}

async function get(sub: string, q = '') {
  const url = new URL(`http://127.0.0.1:3889/api/house/skills${sub}${q}`);
  const r = await room.handle(sub, new Request(url), url, ctx);
  return r!.json() as Promise<any>;
}

beforeAll(() => {
  process.env.HOME = HOME;
  process.env.XDG_DATA_HOME = join(HOME, '.local/share');
  process.env.YMIR_HOME = YHOME;
  process.env.HOUSE_NO_SHIP = '1';
  for (const d of ['bin/agents', 'bin/vault', '.pi', 'RULES', '.agents/skills-local']) mkdirSync(join(REPO, d), { recursive: true });
  for (const f of ['skill-index.sh', 'skill-find.sh', 'skill-vendor-sync.sh']) copyFileSync(join(REAL, 'bin/agents', f), join(REPO, 'bin/agents', f));
  writeFileSync(join(REPO, 'bin/vault/hoard-lib.sh'), '#!/usr/bin/env bash\nymir_home_root() { printf -v "$1" %s "${YMIR_HOME:-/nonexistent}"; }\n');
  skill(join(REPO, '.agents/skills/shipped-one'), 'shipped-one', 'A skill that ships with the repo.');
  skill(join(YHOME, '.agents/skills/home-one'), 'home-one', 'A skill of the operator, kept in the home.');
  skill(join(YHOME, '.agents/skills/vendor/somepack/skills/deep'), 'deep', 'A skill inside a synced vendor pack.');
  writeFileSync(join(YHOME, '.agents/skills/vendor/somepack/.source'), 'name: somepack\nurl: https://example.org/a/b\ncommit: abc\n');
  mkdirSync(join(YHOME, 'hodd/docs'), { recursive: true });
  // a pi-shelf link that points INTO the home: the home's rule must apply to it
  mkdirSync(join(HOME, '.pi/agent/skills'), { recursive: true });
  skill(join(TMP, 'elsewhere/machine-one'), 'machine-one', 'A skill that lives on this machine only.');
  symlinkSync(join(TMP, 'elsewhere/machine-one'), join(HOME, '.pi/agent/skills/machine-one'));
  symlinkSync(join(YHOME, '.agents/skills/home-one'), join(HOME, '.pi/agent/skills/home-link'));
});

afterAll(() => {
  process.env.HOME = saved.HOME;
  process.env.XDG_DATA_HOME = saved.XDG;
  if (saved.YH === undefined) delete process.env.YMIR_HOME; else process.env.YMIR_HOME = saved.YH;
  if (saved.NS === undefined) delete process.env.HOUSE_NO_SHIP; else process.env.HOUSE_NO_SHIP = saved.NS;
  rmSync(TMP, { recursive: true, force: true });
});

describe('the pure readers', () => {
  test('the shelves come from the resolver, all five and the index', () => {
    const sh = parseShelves('ships\t/a\nlocal\t/b\nhome\t/c\nbox\t/d\npi\t/e\nindex\t/c/skills.yaml\n');
    expect(sh.roots.home).toBe('/c');
    expect(sh.index).toBe('/c/skills.yaml');
    expect(() => parseShelves('ships\t/a\n')).toThrow();
  });
  test('the generated index is read back, quotes and all', () => {
    const idx = parseIndex('generated: "2026-12-11T00:00:00Z"\ntotal: 1\nskills:\n  - name: "a"\n    shelf: home\n    pack: "p"\n    path: "a/SKILL.md"\n    description: "says \\"hi\\""\n');
    expect(idx.skills).toEqual([{ name: 'a', shelf: 'home', pack: 'p', path: 'a/SKILL.md', description: 'says "hi"' }]);
  });
  test('a skill with no description is named unfindable', () => {
    expect(frontmatterProblems('# x')).toHaveLength(1);
    expect(frontmatterProblems('---\nname: a\n---\n').join()).toContain('description');
    expect(frontmatterProblems('---\nname: a\ndescription: b\n---\n')).toEqual([]);
  });
  test('a pack is named owner-repo from its URL', () => {
    expect(packName('https://github.com/mattpocock/skills')).toBe('mattpocock-skills');
    expect(packName('https://github.com/Foo/Bar.git')).toBe('foo-bar');
    expect(packName('git@github.com:a/b')).toBe('');
  });
});

describe('the room, against the real resolver', () => {
  test('the room is found by reading the rooms directory', async () => {
    const rooms = await loadRooms();
    expect(rooms.map((r) => r.id)).toContain('skills');
  });

  test('it lists every shelf from one index, and who owns each skill', async () => {
    const r = await post('/reindex', {});
    expect((await r!.json()).ok).toBe(true);
    const all = await get('');
    const by = Object.fromEntries(all.skills.map((s: any) => [s.name, s]));
    expect(by['shipped-one'].owner).toBe('ships');
    expect(by['shipped-one'].editable).toBe(false);
    expect(by['home-one'].owner).toBe('home');
    expect(by['machine-one'].owner).toBe('machine');
    expect(all.shelves.map((s: any) => s.id)).toEqual(['ships', 'local', 'home', 'box', 'pi']);
  });

  test('one skill shows its SKILL.md and files; a path that leaves its shelf is refused', async () => {
    const one = await get('/one', '?shelf=home&path=home-one/SKILL.md');
    expect(one.body).toContain('name: home-one');
    expect(one.files).toContain('SKILL.md');
    await expect(get('/one', '?shelf=home&path=../../../etc/passwd')).rejects.toThrow();
  });

  test('a shipped skill and a vendor-pack skill are never edited here', async () => {
    const a = await post('/save', { shelf: 'ships', path: 'shipped-one/SKILL.md', body: '---\nname: x\ndescription: y\n---\n' });
    expect(a!.status).toBe(409);
    const b = await post('/save', { shelf: 'home', path: 'vendor/somepack/skills/deep/SKILL.md', body: 'x' });
    expect(b!.status).toBe(409);
  });

  test('a home skill is edited, a link into the home carries the home rule, and the index follows', async () => {
    const r = await post('/save', { shelf: 'home', path: 'home-one/SKILL.md', body: '---\nname: home-one\ndescription: Edited from the House gate.\n---\n# home-one\n' });
    const out = await r!.json();
    expect(out.ok).toBe(true);
    expect(out.owner).toBe('home');
    expect(readFileSync(join(YHOME, '.agents/skills/home-one/SKILL.md'), 'utf8')).toContain('Edited from the House gate');
    const via = await get('/one', '?shelf=pi&path=home-link/SKILL.md');
    expect(via.owner).toBe('home');
    const all = await get('');
    expect(all.skills.find((s: any) => s.name === 'home-one').description).toBe('Edited from the House gate.');
  });

  test('a new skill is installed on the home shelf with its front matter', async () => {
    const bad = await post('/install', { name: 'Bad Name', description: 'long enough description' });
    expect(bad!.status).toBe(400);
    const r = await post('/install', { name: 'new-one', description: 'A new skill written from the House gate.' });
    expect((await r!.json()).ok).toBe(true);
    const text = readFileSync(join(YHOME, '.agents/skills/new-one/SKILL.md'), 'utf8');
    expect(frontmatterProblems(text)).toEqual([]);
    const again = await post('/install', { name: 'new-one', description: 'A new skill written from the House gate.' });
    expect(again!.status).toBe(409);
  });

  test('a pack install refuses anything but an https git URL', async () => {
    const r = await post('/install', { url: 'file:///etc' });
    expect(r!.status).toBe(400);
  });

  test('remove moves a skill off its shelf and keeps it; a link is unlinked, never followed', async () => {
    const r = await post('/remove', { shelf: 'pi', path: 'machine-one/SKILL.md' });
    const out = await r!.json();
    expect(out.ok).toBe(true);
    expect(existsSync(join(HOME, '.pi/agent/skills/machine-one'))).toBe(false);
    expect(existsSync(join(TMP, 'elsewhere/machine-one/SKILL.md'))).toBe(true); // the link's target is untouched
    expect(out.kept).toContain('skills-removed');
    const all = await get('');
    expect(all.skills.find((s: any) => s.name === 'machine-one')).toBeUndefined();
    const ships = await post('/remove', { shelf: 'ships', path: 'shipped-one/SKILL.md' });
    expect(ships!.status).toBe(409);
  });

  test('a home skill is retired, never moved: it leaves the index, stays on disk, and comes back on restore', async () => {
    const r = await post('/remove', { shelf: 'home', path: 'new-one/SKILL.md' });
    const out = await r!.json();
    expect(out.ok).toBe(true);
    expect(out.retired).toBe('new-one');
    expect(existsSync(join(YHOME, '.agents/skills/new-one/SKILL.md'))).toBe(true);
    expect(parseRetired(readFileSync(join(YHOME, '.agents/skills/.retired'), 'utf8'))).toEqual(['new-one']);
    let all = await get('');
    expect(all.skills.find((s: any) => s.name === 'new-one')).toBeUndefined();
    expect(all.retired).toEqual(['new-one']);
    const pack = await (await post('/remove', { shelf: 'home', path: 'vendor/somepack/skills/deep/SKILL.md' }))!.json();
    expect(pack.retired).toBe('vendor/somepack'); // a synced pack goes whole
    const back = await (await post('/restore', { folder: 'new-one' }))!.json();
    expect(back.ok).toBe(true);
    all = await get('');
    expect(all.skills.find((s: any) => s.name === 'new-one')).toBeDefined();
    expect(all.retired).toEqual(['vendor/somepack']);
    expect((await post('/restore', { folder: 'never-was' }))!.status).toBe(404);
  });

  test('an action from another origin is refused', async () => {
    const r = await post('/reindex', {}, { origin: 'http://evil.example' });
    expect(r!.status).toBe(403);
  });
});
