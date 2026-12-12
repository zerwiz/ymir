/* The Harnesses room against a stand-in bin/seat/harness-cli.sh that answers two seats and records each update —
 * no harness on this seat is updated by a test. The door itself is tested in bin/seat/tests/test_harness_cli.sh. */
import { afterAll, beforeAll, describe, expect, setDefaultTimeout, test } from 'bun:test';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { behind, parseSeats, room } from './rooms/50-harnesses.ts';
import type { HouseCtx } from './lib.ts';

setDefaultTimeout(30_000);

const TMP = mkdtempSync(join(tmpdir(), 'house-harn-'));
const REPO = join(TMP, 'repo');
const LOG = join(TMP, 'cli.log');
const ctx: HouseCtx = { root: REPO, home: join(TMP, 'home'), peer: '127.0.0.1' };

function post(sub: string, b: unknown) {
  const url = new URL(`http://127.0.0.1:3889/api/house/harnesses${sub}`);
  return room.handle(sub, new Request(url, { method: 'POST', headers: { origin: 'http://127.0.0.1:3889', 'content-type': 'application/json' }, body: JSON.stringify(b) }), url, ctx);
}

beforeAll(() => {
  mkdirSync(join(REPO, 'bin/seat'), { recursive: true });
  const seats = JSON.stringify([
    { seat: 'here', self: true, answer: { seat: 'here', harnesses: [{ name: 'fakeh', label: 'Fake', road: 'mise', path: '/x', version: '1.0', newest: '1.1', update: 'mise upgrade fakeh' }] } },
    { seat: 'yonder', self: false, answer: { error: 'no answer over the road (yonder.example)' } },
  ]);
  writeFileSync(join(REPO, 'bin/seat/harness-cli.sh'), `#!/usr/bin/env bash\nprintf '%s\\n' "$*" >> '${LOG}'\ncase "$1" in\n  seats) printf '%s\\n' '${seats}' ;;\n  update) [ "$2" = fakeh ] && echo "harness-cli: Fake 1.0 -> 1.1" || { echo "harness-cli: no harness named $2" >&2; exit 1; } ;;\nesac\n`);
});

afterAll(() => rmSync(TMP, { recursive: true, force: true }));

describe('the pure readers', () => {
  test('seats are read, a broken answer is none', () => {
    expect(parseSeats('[{"seat":"a","self":true,"answer":{}}]')).toHaveLength(1);
    expect(parseSeats('nope')).toEqual([]);
  });
  test('behind only when both versions are known', () => {
    expect(behind({ version: '1', newest: '2' })).toBe(true);
    expect(behind({ version: '2', newest: '2' })).toBe(false);
    expect(behind({ version: '', newest: '2' })).toBeNull();
    expect(behind({ version: '1', newest: '' })).toBeNull();
  });
});

describe('the room', () => {
  test('every seat is read, and a seat that did not answer says why', async () => {
    const r = await post('/refresh', {});
    const out = (await r!.json()) as any;
    expect(out.seats.map((s: any) => s.seat)).toEqual(['here', 'yonder']);
    expect(out.seats[1].answer.error).toContain('no answer');
  });
  test('an update names the harness and the seat to the door', async () => {
    const out = (await (await post('/update', { harness: 'fakeh', seat: 'yonder' }))!.json()) as any;
    expect(out.ok).toBe(true);
    expect(readFileSync(LOG, 'utf8')).toContain('update fakeh --seat yonder');
  });
  test('a failed update says so; a bad name never reaches the door', async () => {
    expect((await post('/update', { harness: 'missing', seat: 'here' }))!.status).toBe(502);
    expect((await post('/update', { harness: 'x; rm -rf ~', seat: 'here' }))!.status).toBe(400);
    expect(readFileSync(LOG, 'utf8')).not.toContain('rm -rf');
  });
});
