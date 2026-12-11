/* The Instructions room, against the REAL render (bin/agents/seat-identity.sh + bin/seat/seat-surface.sh copied
 * into a scratch repo) with a scratch HOME and home — the operator's seat files are never touched. */
import { afterAll, beforeAll, describe, expect, setDefaultTimeout, test } from 'bun:test';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { instructionsFile, parseCheck, parseSurfaces, room } from './rooms/20-instructions.ts';
import type { HouseCtx } from './lib.ts';

setDefaultTimeout(60_000);

const REAL = resolve(import.meta.dir, '../../../..');
const TMP = mkdtempSync(join(tmpdir(), 'house-instr-'));
const REPO = join(TMP, 'repo');
const HOME = join(TMP, 'fakehome');
const YHOME = join(TMP, 'home');
const ctx: HouseCtx = { root: REPO, home: YHOME, peer: '127.0.0.1' };
const saved = { HOME: process.env.HOME, YH: process.env.YMIR_HOME, NS: process.env.HOUSE_NO_SHIP, HOST: process.env.YMIR_HOST };

function post(sub: string, b: unknown) {
  const url = new URL(`http://127.0.0.1:3889/api/house/instructions${sub}`);
  const req = new Request(url, { method: 'POST', headers: { origin: 'http://127.0.0.1:3889', 'content-type': 'application/json' }, body: JSON.stringify(b) });
  return room.handle(sub, req, url, ctx);
}
async function get() {
  const url = new URL('http://127.0.0.1:3889/api/house/instructions');
  return (await room.handle('', new Request(url), url, ctx))!.json() as Promise<any>;
}

beforeAll(() => {
  process.env.HOME = HOME;
  process.env.YMIR_HOME = YHOME;
  process.env.HOUSE_NO_SHIP = '1';
  process.env.YMIR_HOST = 'fixturehost';
  for (const d of ['bin/agents', 'bin/seat', 'bin/vault', '.pi', 'RULES', '.agents/agents']) mkdirSync(join(REPO, d), { recursive: true });
  copyFileSync(join(REAL, 'bin/agents/seat-identity.sh'), join(REPO, 'bin/agents/seat-identity.sh'));
  copyFileSync(join(REAL, 'bin/seat/seat-surface.sh'), join(REPO, 'bin/seat/seat-surface.sh'));
  copyFileSync(join(REAL, 'AGENTS.md'), join(REPO, 'AGENTS.md'));
  writeFileSync(join(REPO, '.agents/agents/brokk.md'), '# role\n');
  mkdirSync(join(YHOME, 'hodd/identity'), { recursive: true });
  writeFileSync(join(YHOME, 'hodd/identity/seats.yaml'), 'version: 1\nseats:\n  fixturehost: {primary: Testseat, role: counsellor, status: proposed, role_file: .agents/agents/brokk.md}\n');
  writeFileSync(join(YHOME, 'hodd/identity/operator.yaml'), 'allfather:\n  display: Fixture Operator\n');
  // the harnesses "present" on this scratch seat: pi and Claude Code
  mkdirSync(join(HOME, '.pi/agent/extensions'), { recursive: true });
  mkdirSync(join(HOME, '.claude'), { recursive: true });
});

afterAll(() => {
  process.env.HOME = saved.HOME;
  for (const [k, v] of [['YMIR_HOME', saved.YH], ['HOUSE_NO_SHIP', saved.NS], ['YMIR_HOST', saved.HOST]] as const) {
    if (v === undefined) delete process.env[k]; else process.env[k] = v;
  }
  rmSync(TMP, { recursive: true, force: true });
});

describe('the pure readers', () => {
  test('surfaces are named by harness and keep their state', () => {
    const s = parseSurfaces('/h/.pi/agent/AGENTS.md\t/h/.pi/agent/AGENTS.seat.md\tseat\n/h/.gemini/GEMINI.md\t\tno-harness\n');
    expect(s.map((x) => [x.harness, x.state])).toEqual([['pi', 'seat'], ['Gemini CLI', 'no-harness']]);
  });
  test('check lines are judged by their mark', () => {
    const c = parseCheck('seat-surface: seat file names X ✓\nseat-surface: seat file LOST the clarity law\n');
    expect(c.map((x) => x.ok)).toEqual([true, false]);
  });
  test('the two files live in the home, one for every seat and one per host', () => {
    expect(instructionsFile('/y', 'all', 'h')).toBe('/y/hodd/identity/instructions.md');
    expect(instructionsFile('/y', 'seat', 'h')).toBe('/y/hodd/identity/instructions.h.md');
  });
});

describe('the room, against the real render', () => {
  test('a save renders into every harness present, passes the check, and the files read back', async () => {
    const r = await post('/save', { scope: 'all', body: 'Answer in Swedish when asked in Swedish.' });
    const out = await r!.json();
    expect(out.check.ok).toBe(true);
    expect(out.ok).toBe(true);
    const render = readFileSync(join(HOME, '.pi/agent/AGENTS.seat.md'), 'utf8');
    expect(render).toContain('Answer in Swedish when asked in Swedish.');
    expect(render.indexOf('Answer in Swedish')).toBeGreaterThan(render.indexOf('Ymir — the agent contract (core)'));
    const v = await get();
    expect(v.files.all.body).toContain('Answer in Swedish');
    expect(v.seat.name).toBe('Testseat');
    const pi = v.surfaces.find((s: any) => s.harness === 'pi');
    expect(pi.state).toBe('seat');
    expect(v.surfaces.find((s: any) => s.harness === 'Codex').state).toBe('no-harness');
    expect(v.renders.claude.body).toContain('Answer in Swedish');
  });

  test('this seat has its own file, and clearing a file takes its section out of the render', async () => {
    await post('/save', { scope: 'seat', body: 'This seat keeps the GPU free after 22:00.' });
    expect(readFileSync(join(HOME, '.pi/agent/AGENTS.seat.md'), 'utf8')).toContain('For this seat (fixturehost)');
    await post('/save', { scope: 'seat', body: '' });
    await post('/save', { scope: 'all', body: '' });
    expect(readFileSync(join(HOME, '.pi/agent/AGENTS.seat.md'), 'utf8')).not.toContain("The operator's own instructions");
  });

  test('a refused render puts the old text back', async () => {
    await post('/save', { scope: 'all', body: 'Kept text.' });
    // Break the render: a roster with no entry for this seat makes seat-identity refuse to render.
    const roster = join(YHOME, 'hodd/identity/seats.yaml');
    const good = readFileSync(roster, 'utf8');
    writeFileSync(roster, 'version: 1\nseats: {}\n');
    const r = await post('/save', { scope: 'all', body: 'This text must not stay.' });
    writeFileSync(roster, good);
    expect(r!.status).toBe(409);
    expect(readFileSync(instructionsFile(YHOME, 'all'), 'utf8')).toBe('Kept text.\n');
  });

  test('a save with no scope, or too large, is refused', async () => {
    expect((await post('/save', { body: 'x' }))!.status).toBe(400);
    expect((await post('/save', { scope: 'all', body: 'x'.repeat(70 * 1024) }))!.status).toBe(413);
  });
});
