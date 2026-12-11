/* The Themes room against a scratch home and the repo's own token file. */
import { afterAll, beforeAll, describe, expect, test } from 'bun:test';
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { contrast, groundColour, parseTheme, renderTheme, room } from './rooms/70-themes.ts';
import type { HouseCtx } from './lib.ts';

const REAL = resolve(import.meta.dir, '../../../..');
const TMP = mkdtempSync(join(tmpdir(), 'house-theme-'));
const ctx: HouseCtx = { root: REAL, home: join(TMP, 'home'), peer: '127.0.0.1' };
const saved = process.env.HOUSE_NO_SHIP;

function post(b: unknown) {
  const url = new URL('http://127.0.0.1:3889/api/house/themes/save');
  return room.handle('/save', new Request(url, { method: 'POST', headers: { origin: 'http://127.0.0.1:3889', 'content-type': 'application/json' }, body: JSON.stringify(b) }), url, ctx);
}
async function view() {
  const url = new URL('http://127.0.0.1:3889/api/house/themes');
  return (await room.handle('', new Request(url), url, ctx))!.json() as Promise<any>;
}

beforeAll(() => { process.env.HOUSE_NO_SHIP = '1'; });
afterAll(() => {
  if (saved === undefined) delete process.env.HOUSE_NO_SHIP; else process.env.HOUSE_NO_SHIP = saved;
  rmSync(TMP, { recursive: true, force: true });
});

describe('the pure parts', () => {
  test('contrast is the WCAG ratio', () => {
    expect(contrast('#ffffff', '#000000')).toBe(21);
    expect(contrast('#777777', '#777777')).toBe(1);
    expect(contrast('nope', '#000000')).toBe(0);
  });
  test('the ground is read from the one token file', () => {
    expect(groundColour(readFileSync(join(REAL, 'midgard/design-system/tokens.css'), 'utf8'))).toMatch(/^#[0-9a-fA-F]{6}$/);
  });
  test('a theme survives a round trip; a broken file is none', () => {
    const t = { accent: 'custom', custom: '#654321', density: 'compact' as const };
    expect(parseTheme(renderTheme(t))).toEqual(t);
    expect(parseTheme('')).toBeNull();
    expect(parseTheme(': : :')).toBeNull();
  });
});

describe('the room', () => {
  test('no house theme until one is chosen; every preset carries its contrast', async () => {
    const v = await view();
    expect(v.theme).toBeNull();
    const bone = v.presets.find((p: any) => p.id === 'cyan');
    expect(bone.contrast).toBeGreaterThan(4.5);
    expect(v.presets.find((p: any) => p.id === 'realm').contrast).toBeNull();
  });
  test('a preset and a custom colour are saved to the home; anything else is refused', async () => {
    expect((await (await post({ accent: 'violet', density: 'compact' }))!.json() as any).ok).toBe(true);
    expect((await view()).theme).toEqual({ accent: 'violet', custom: null, density: 'compact' });
    expect((await post({ accent: 'custom', custom: '#a08060', density: 'comfortable' }))!.status).toBe(200);
    expect(readFileSync(join(ctx.home, 'hodd/identity/theme.yaml'), 'utf8')).toContain('custom: "#a08060"');
    expect((await post({ accent: 'nope' }))!.status).toBe(400);
    expect((await post({ accent: 'custom', custom: 'red; }' }))!.status).toBe(400);
    expect(existsSync(join(ctx.home, 'hodd/identity/theme.yaml'))).toBe(true);
  });
});
