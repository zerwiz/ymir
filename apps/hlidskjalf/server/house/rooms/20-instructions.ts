/* The Instructions room — one editor over what every agent loads.
 *
 * Every harness on this seat reads one rendered file (bin/seat/seat-surface.sh links them: pi, Claude Code,
 * Codex, Cursor, Gemini, Hermes). The render is the seat's header, the pinned core (the repo's AGENTS.md)
 * and, after it, the operator's own instructions from the home:
 *
 *   $YMIR_HOME/hodd/identity/instructions.md          for every seat
 *   $YMIR_HOME/hodd/identity/instructions.<host>.md   for this seat only
 *
 * This room edits those two files and nothing else. A save goes through the existing render
 * (bin/seat/seat-surface.sh) and its --check; when the check fails the old text is put back and rendered
 * again, so a save can never leave the harnesses on a render the check refuses. The core is shown
 * read-only: it is the public contract and changes by pull request.
 *
 *   GET  /api/house/instructions          the two files, every harness file and its state, the renders
 *   POST /api/house/instructions/check    seat-surface.sh --check
 *   POST /api/house/instructions/save     {scope: "all" | "seat", body}
 */
import { existsSync, mkdirSync, statSync, writeFileSync } from 'node:fs';
import { hostname } from 'node:os';
import { dirname, join, relative } from 'node:path';
import { body, door, homeShip, json, ownWindowOnly, readText, run, type HouseCtx, type Room } from '../lib.ts';

export type Scope = 'all' | 'seat';

export function seatHost(): string {
  return (process.env.YMIR_HOST || hostname().split('.')[0]).trim();
}

export function instructionsFile(home: string, scope: Scope, host = seatHost()): string {
  return join(home, 'hodd/identity', scope === 'all' ? 'instructions.md' : `instructions.${host}.md`);
}

export interface Surface {
  file: string;
  target: string;
  state: 'seat' | 'other' | 'absent' | 'no-harness';
  harness: string;
}

const HARNESS_OF: [RegExp, string][] = [
  [/\/\.pi\/agent\//, 'pi'],
  [/\/\.claude\//, 'Claude Code'],
  [/\/\.codex\//, 'Codex'],
  [/\/\.cursorrules$/, 'Cursor'],
  [/\/\.gemini\//, 'Gemini CLI'],
  [/\/\.hermes\//, 'Hermes'],
];

export function parseSurfaces(text: string): Surface[] {
  return text
    .split('\n')
    .filter((l) => l.trim())
    .map((l) => {
      const [file, target = '', state = 'absent'] = l.split('\t');
      const harness = HARNESS_OF.find(([re]) => re.test(file))?.[1] ?? 'another harness';
      return { file, target, state: state as Surface['state'], harness };
    });
}

/** Lines seat-surface.sh --check prints, each judged ok (✓) or not. */
export function parseCheck(text: string): { ok: boolean; line: string }[] {
  return text
    .split('\n')
    .filter((l) => l.startsWith('seat-surface:'))
    .map((l) => ({ ok: l.includes('✓') || /every harness reads/.test(l), line: l.replace(/^seat-surface:\s*/, '') }));
}

let lastCheck: { at: string; ok: boolean; lines: { ok: boolean; line: string }[] } | null = null;

async function surfaceDoor(ctx: HouseCtx, ...args: string[]) {
  return run(['bash', door(ctx, 'bin/seat/seat-surface.sh'), ...args], {
    cwd: ctx.root,
    timeoutMs: 60_000,
    env: { YMIR_HOME: ctx.home },
  });
}

async function check(ctx: HouseCtx) {
  const r = await surfaceDoor(ctx, '--check');
  lastCheck = { at: new Date().toISOString(), ok: r.code === 0, lines: parseCheck(r.out + r.err) };
  if (!lastCheck.lines.length) lastCheck.lines = [{ ok: false, line: (r.out + r.err).trim().slice(0, 400) || 'no answer' }];
  return lastCheck;
}

function fileView(path: string) {
  const exists = existsSync(path);
  return {
    path,
    exists,
    body: exists ? readText(path) : '',
    updated: exists ? statSync(path).mtime.toISOString() : null,
  };
}

async function view(ctx: HouseCtx) {
  const host = seatHost();
  const s = await surfaceDoor(ctx, '--surfaces');
  const surfaces = s.code === 0 ? parseSurfaces(s.out) : [];
  const name = await run(['bash', door(ctx, 'bin/agents/seat-identity.sh'), host], {
    cwd: ctx.root, timeoutMs: 15_000, env: { YMIR_HOME: ctx.home },
  });
  const piRender = surfaces.find((x) => x.harness === 'pi')?.target || join(process.env.HOME ?? '', '.pi/agent/AGENTS.seat.md');
  const claudeRender = surfaces.find((x) => x.harness === 'Claude Code')?.target || join(process.env.HOME ?? '', '.pi/agent/CLAUDE.seat.md');
  const claudeText = readText(claudeRender);
  const core = claudeText.match(/^@(\/.+AGENTS\.md)$/m)?.[1] ?? '';
  return {
    doc: 'docs/features/the-house-instructions.md',
    seat: { host, name: name.code === 0 ? name.out.trim() : null },
    files: { all: fileView(instructionsFile(ctx.home, 'all', host)), seat: fileView(instructionsFile(ctx.home, 'seat', host)) },
    surfaces,
    surfacesError: s.code === 0 ? null : (s.out + s.err).trim().slice(0, 300),
    renders: {
      agents: { path: piRender, body: readText(piRender) },
      claude: { path: claudeRender, body: claudeText },
    },
    core: { path: core, body: core ? readText(core) : '', why: 'the public contract: it changes by pull request, never from here' },
    check: lastCheck,
  };
}

async function save(ctx: HouseCtx, b: { scope?: string; body?: string }) {
  const scope = b.scope === 'seat' ? 'seat' : b.scope === 'all' ? 'all' : null;
  if (!scope) return json({ ok: false, error: 'say which file: scope "all" (every seat) or "seat" (this seat)' }, 400);
  const text = String(b.body ?? '');
  if (text.length > 64 * 1024) return json({ ok: false, error: 'instructions over 64 KB are refused: every agent loads them on every turn' }, 413);
  const file = instructionsFile(ctx.home, scope);
  const before = existsSync(file) ? readText(file) : null;
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, text.trim() ? `${text.trimEnd()}\n` : '');
  const rendered = await surfaceDoor(ctx);
  const judged = await check(ctx);
  if (rendered.code !== 0 || !judged.ok) {
    // Put the old text back and render again: the harnesses never stay on a render the check refuses.
    if (before === null) writeFileSync(file, ''); else writeFileSync(file, before);
    await surfaceDoor(ctx);
    await check(ctx);
    return json({
      ok: false,
      error: 'the render or its check refused this text; the old instructions are back',
      render: (rendered.out + rendered.err).trim().slice(-600),
      check: judged,
    }, 409);
  }
  const rel = relative(ctx.home, file);
  const shipped = await homeShip(ctx, `instructions: ${scope === 'all' ? 'every seat' : `seat ${seatHost()}`} (House gate)`, [rel]);
  return json({ ok: true, file, render: (rendered.out + rendered.err).trim().split('\n').slice(-3), check: judged, shipped });
}

export const room: Room = {
  id: 'instructions',
  label: 'Instructions',
  deck: 'What every agent loads · your own instructions, rendered into every harness',
  routes: [
    { method: 'GET', path: '/api/house/instructions', does: 'the two instruction files, every harness file and its state, the renders, the core' },
    { method: 'POST', path: '/api/house/instructions/check', does: 'bin/seat/seat-surface.sh --check' },
    { method: 'POST', path: '/api/house/instructions/save', does: '{scope: all|seat, body} write, render every harness, check; put back on a refusal' },
  ],
  async handle(sub, req, _url, ctx) {
    if (req.method === 'GET') return sub === '' || sub === '/' ? json(await view(ctx)) : null;
    if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405);
    const refusal = ownWindowOnly(req, ctx.peer);
    if (refusal) return refusal;
    if (sub === '/check') return json(await check(ctx));
    if (sub === '/save') return save(ctx, await body(req));
    return null;
  },
};
