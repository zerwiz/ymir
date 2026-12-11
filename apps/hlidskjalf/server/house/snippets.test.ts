/* The Snippets room against a scratch home whose project registry names two places. */
import { afterAll, beforeAll, describe, expect, setDefaultTimeout, test } from 'bun:test';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { parseSnippet, placeFolder, registryPlaces, renderSnippet, room, slug } from './rooms/60-snippets.ts';
import type { HouseCtx } from './lib.ts';

setDefaultTimeout(30_000);

const TMP = mkdtempSync(join(tmpdir(), 'house-snip-'));
const HOME = join(TMP, 'home');
const ctx: HouseCtx = { root: TMP, home: HOME, peer: '127.0.0.1' };
const saved = process.env.HOUSE_NO_SHIP;

function post(sub: string, b: unknown) {
  const url = new URL(`http://127.0.0.1:3889/api/house/snippets${sub}`);
  return room.handle(sub, new Request(url, { method: 'POST', headers: { origin: 'http://127.0.0.1:3889', 'content-type': 'application/json' }, body: JSON.stringify(b) }), url, ctx);
}
async function view() {
  const url = new URL('http://127.0.0.1:3889/api/house/snippets');
  return (await room.handle('', new Request(url), url, ctx))!.json() as Promise<any>;
}

beforeAll(() => {
  process.env.HOUSE_NO_SHIP = '1';
  mkdirSync(join(HOME, 'hodd/identity'), { recursive: true });
  writeFileSync(join(HOME, 'hodd/identity/projects.yaml'), 'projects:\n  - id: a\n    board:\n      place: studio/Óðrerir\n  - id: b\n    place: studio/Alpha\n  - id: c\n    place: trello.com/b/abc (old board)\n  - id: d\n    place: Trello "Board"\n');
});
afterAll(() => {
  if (saved === undefined) delete process.env.HOUSE_NO_SHIP; else process.env.HOUSE_NO_SHIP = saved;
  rmSync(TMP, { recursive: true, force: true });
});

describe('the pure readers', () => {
  test('the places come from the project registry, never a board URL', () => {
    expect(registryPlaces(readFileSync(join(HOME, 'hodd/identity/projects.yaml'), 'utf8'))).toEqual(['mine', 'studio/Alpha', 'studio/Óðrerir']);
  });
  test('a place and a title become safe names', () => {
    expect(placeFolder('studio/Óðrerir')).toBe('studio--odrerir');
    expect(placeFolder('whynot/Smíðja factory')).toBe('whynot--smidja-factory');
    expect(placeFolder('mine')).toBe('mine');
    expect(slug('Review a PR — carefully!')).toBe('review-a-pr-carefully');
  });
  test('a snippet survives a round trip, quotes and all', () => {
    const s = { place: 'studio/Alpha', title: 'Say "hi"', tags: ['a', 'b'], author: 'seat', updated: '2026-12-11', retired: false, body: 'line one\nline two\n' };
    expect(parseSnippet('x/y', renderSnippet(s))).toEqual({ id: 'x/y', ...s });
  });
});

describe('the room', () => {
  test('a snippet is saved for a place, read back, edited, retired and restored — never deleted', async () => {
    const a = (await (await post('/save', { place: 'studio/Alpha', title: 'Review a pull request', tags: 'review, PR', body: 'Read the diff, then the tests.' }))!.json()) as any;
    expect(a.ok).toBe(true);
    expect(a.id).toBe('studio--alpha/review-a-pull-request');
    const file = join(HOME, 'hodd/snippets/studio--alpha/review-a-pull-request.md');
    expect(existsSync(file)).toBe(true);
    let v = await view();
    expect(v.snippets[0]).toMatchObject({ place: 'studio/Alpha', title: 'Review a pull request', tags: ['review', 'pr'], retired: false });
    await post('/save', { id: a.id, title: 'Review a pull request', body: 'Read the tests first.' });
    expect(readFileSync(file, 'utf8')).toContain('Read the tests first.');
    await post('/retire', { id: a.id });
    expect(readFileSync(file, 'utf8')).toContain('retired: true');
    v = await view();
    expect(v.snippets[0].retired).toBe(true);
    await post('/restore', { id: a.id });
    expect(readFileSync(file, 'utf8')).not.toContain('retired: true');
  });
  test('two snippets with one title get two files', async () => {
    const one = (await (await post('/save', { place: 'mine', title: 'Morning', body: 'a' }))!.json()) as any;
    const two = (await (await post('/save', { place: 'mine', title: 'Morning', body: 'b' }))!.json()) as any;
    expect(one.id).toBe('mine/morning');
    expect(two.id).toBe('mine/morning-2');
  });
  test('a place outside the registry, an empty snippet and a path trick are refused', async () => {
    expect((await post('/save', { place: 'elsewhere/Nope', title: 't', body: 'b' }))!.status).toBe(400);
    expect((await post('/save', { place: 'mine', title: '', body: 'b' }))!.status).toBe(400);
    expect((await post('/retire', { id: '../../etc/passwd' }))!.status).toBe(404);
  });
});
