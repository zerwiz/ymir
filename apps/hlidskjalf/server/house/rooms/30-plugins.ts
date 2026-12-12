/* The Plugins room — pi packages, Ymir's own extensions and skill packs as installable items, and a small
 * marketplace of public ones, through the roads that already exist:
 *
 *   pi packages     pi's own road: `pi list`, `pi install <source>`, `pi remove <source>` (run from $HOME, so a
 *                   checkout's own .pi/extensions never joins the run). The packages Ymir REQUIRES are named once,
 *                   in .agents/harnesses/pi.yaml `packages:`; removing one is refused (it would remove a feature).
 *   Ymir's extensions  the serving tree (bin/seat/valknut-load.sh --ext-home), read-only: they ship with Ymir and
 *                   change by pull request. `valknut-load.sh --check` is shown as the one-home verdict.
 *   skill packs     the vendor road, through the Skills room (bin/agents/skill-vendor-sync.sh).
 *   the marketplace registry/marketplace.yaml — public items only.
 *
 *   GET  /api/house/plugins           packages, extensions, packs, the marketplace, the last valknut verdict
 *   POST /api/house/plugins/check     bin/seat/valknut-load.sh --check (one home, every figure linked)
 *   POST /api/house/plugins/install   {kind: "pi-package" | "skill-pack", source}
 *   POST /api/house/plugins/remove    {kind: "pi-package", source}
 */
import { existsSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { body, door, json, ownWindowOnly, readText, run, type HouseCtx, type Room } from '../lib.ts';
import { install as installSkillOrPack } from './10-skills.ts';

export interface PiPackage {
  source: string;
  path: string;
  scope: 'user' | 'project';
}

/** `pi list`: a heading per scope, then "  <source>" and "    <path>" per package. */
export function parsePiList(text: string): PiPackage[] {
  const out: PiPackage[] = [];
  let scope: PiPackage['scope'] = 'user';
  let cur: PiPackage | null = null;
  for (const line of text.split('\n')) {
    if (/^\S.*packages:\s*$/i.test(line)) {
      scope = /project/i.test(line) ? 'project' : 'user';
      continue;
    }
    const src = line.match(/^ {2}(\S.*)$/);
    if (src) {
      cur = { source: src[1].trim(), path: '', scope };
      out.push(cur);
      continue;
    }
    const p = line.match(/^ {4}(\S.*)$/);
    if (p && cur) cur.path = p[1].trim();
  }
  return out;
}

/** The package name a source names, without a version: npm:@a/b@^1 -> @a/b. */
export function packageName(source: string): string {
  const s = source.replace(/^npm:/, '');
  const at = s.startsWith('@') ? s.indexOf('@', 1) : s.indexOf('@');
  return at > 0 ? s.slice(0, at) : s;
}

const SOURCE = /^(npm:(@[a-z0-9._-]+\/)?[a-z0-9._-]+(@[A-Za-z0-9.^~<>=*_-]+)?|git:[A-Za-z0-9._\/:@-]+|https:\/\/github\.com\/[A-Za-z0-9._-]+\/[A-Za-z0-9._-]+(\.git)?)$/;

export function validSource(source: string): boolean {
  return SOURCE.test(source) && source.length <= 200;
}

/** The packages Ymir requires: .agents/harnesses/pi.yaml `packages:`. */
export function requiredPackages(root: string): string[] {
  try {
    const d = Bun.YAML.parse(readText(join(root, '.agents/harnesses/pi.yaml'))) as { packages?: string[] };
    return (d.packages ?? []).map(String);
  } catch {
    return [];
  }
}

export interface MarketItem {
  id: string;
  kind: 'pi-package' | 'skill-pack';
  source: string;
  what: string;
  upstream?: string;
  license?: string;
}

export function marketplace(root: string): MarketItem[] {
  try {
    const d = Bun.YAML.parse(readText(join(root, 'registry/marketplace.yaml'))) as { items?: MarketItem[] };
    return (d.items ?? []).filter((i) => i && (i.kind === 'pi-package' || i.kind === 'skill-pack') && i.source);
  } catch {
    return [];
  }
}

/** The extensions README's table: `file` | role | purpose. */
export function extensionNotes(readme: string): Record<string, string> {
  const out: Record<string, string> = {};
  for (const line of readme.split('\n')) {
    const m = line.match(/^\|\s*`([^`]+)`[^|]*\|[^|]*\|\s*(.+?)\s*\|\s*$/);
    if (!m) continue;
    const key = m[1].replace(/\/index\.ts$/, '').replace(/\/$/, '');
    out[key] = m[2].replace(/`/g, '');
  }
  return out;
}

function piEnv(): Record<string, string> {
  return { PI_SKIP_VERSION_CHECK: '1' };
}

/** Which pi answers. The gate's unit runs on a trimmed PATH, so a bare `pi` can be invisible there; the
 * house's one answer is bin/model/catalog.sh --which-pi. Remembered for the life of the gate. */
const piBin = new Map<string, Promise<string>>();

export function parseWhichPi(text: string): string {
  return text.match(/^\s*"([^"]+)","[^"]*","[^"]*"\s*$/m)?.[1] ?? '';
}

function whichPi(ctx: HouseCtx): Promise<string> {
  let found = piBin.get(ctx.root);
  if (!found) {
    found = run(['bash', door(ctx, 'bin/model/catalog.sh'), '--which-pi'], { cwd: ctx.root, timeoutMs: 30_000 })
      .then((r) => parseWhichPi(r.out) || 'pi');
    piBin.set(ctx.root, found);
  }
  return found;
}

export async function pi(ctx: HouseCtx, args: string[], timeoutMs: number) {
  // Run from $HOME: a checkout's .pi/extensions must never join a package operation (RULES/13).
  return run([await whichPi(ctx), ...args], { cwd: process.env.HOME || ctx.home, timeoutMs, env: piEnv() });
}

let lastCheck: { at: string; ok: boolean; rows: { label: string; verdict: string; ok: boolean }[] } | null = null;

export function parseValknut(text: string) {
  const rows: { label: string; verdict: string; ok: boolean }[] = [];
  for (const line of text.split('\n')) {
    const m = line.match(/^ {2}(\S.*?)\s{2,}(PASS|FAIL|WARN|SKIP)\b(.*)$/);
    if (m) rows.push({ label: m[1].trim(), verdict: `${m[2]}${m[3]}`.trim(), ok: m[2] !== 'FAIL' });
  }
  return rows;
}

async function check(ctx: HouseCtx) {
  const r = await run(['bash', door(ctx, 'bin/seat/valknut-load.sh'), '--check'], {
    cwd: ctx.root, timeoutMs: 180_000, env: { YMIR_HOME: ctx.home },
  });
  lastCheck = { at: new Date().toISOString(), ok: r.code === 0, rows: parseValknut(r.out + r.err) };
  return lastCheck;
}

async function extHome(ctx: HouseCtx): Promise<string> {
  const r = await run(['bash', door(ctx, 'bin/seat/valknut-load.sh'), '--ext-home'], {
    cwd: ctx.root, timeoutMs: 30_000, env: { YMIR_HOME: ctx.home },
  });
  const m = r.out.match(/^\s*"([^"]+)","[^"]*","[^"]*","([^"]+)"/m);
  return m ? m[2] : join(ctx.root, '.pi/extensions');
}

function packs(home: string) {
  const dir = join(home, '.agents/skills/vendor');
  if (!existsSync(dir)) return [];
  return readdirSync(dir)
    .filter((n) => existsSync(join(dir, n, '.source')))
    .map((n) => {
      const src = readText(join(dir, n, '.source'));
      const f = (k: string) => src.match(new RegExp(`^${k}:\\s*(.*)$`, 'm'))?.[1]?.trim() ?? '';
      return { name: n, url: f('url'), commit: f('commit').slice(0, 12), license: f('license'), synced: f('synced'), skills: Number(f('skills') || 0) || null };
    });
}

async function view(ctx: HouseCtx) {
  const required = requiredPackages(ctx.root);
  const requiredNames = new Set(required.map(packageName));
  const listed = await pi(ctx, ['list'], 60_000);
  const installed = listed.code === 0 ? parsePiList(listed.out) : [];
  const tree = await extHome(ctx);
  const notes = extensionNotes(readText(join(tree, 'README.md')));
  const extensions = existsSync(tree)
    ? readdirSync(tree)
        .filter((n) => n !== 'lib' && n !== 'README.md' && !n.startsWith('.'))
        .filter((n) => n.endsWith('.ts') || n.endsWith('.js') || existsSync(join(tree, n, 'index.ts')) || existsSync(join(tree, n, 'index.js')))
        .map((n) => ({ name: n.replace(/\.(ts|js)$/, ''), file: n, dir: statSync(join(tree, n)).isDirectory(), what: notes[n] ?? notes[n.replace(/\.(ts|js)$/, '')] ?? '' }))
    : [];
  const installedNames = new Set(installed.map((p) => packageName(p.source)));
  const vendor = packs(ctx.home);
  const vendorUrls = new Set(vendor.map((p) => p.url.replace(/\.git$/, '')));
  return {
    doc: 'docs/features/the-house-plugins.md',
    pi: {
      answered: listed.code === 0,
      error: listed.code === 0 ? null : (listed.err || listed.out).trim().slice(0, 300),
      packages: installed.map((p) => ({ ...p, name: packageName(p.source), required: requiredNames.has(packageName(p.source)) })),
      required,
      missing: required.filter((s) => !installedNames.has(packageName(s))),
    },
    extensions: { tree, items: extensions, check: lastCheck },
    packs: vendor,
    marketplace: marketplace(ctx.root).map((i) => ({
      ...i,
      installed: i.kind === 'pi-package' ? installedNames.has(packageName(i.source)) : vendorUrls.has(i.source.replace(/\.git$/, '')),
      required: i.kind === 'pi-package' && requiredNames.has(packageName(i.source)),
    })),
  };
}

async function install(ctx: HouseCtx, b: { kind?: string; source?: string }) {
  const source = String(b.source ?? '').trim();
  if (b.kind === 'skill-pack') return installSkillOrPack(ctx, { url: source });
  if (b.kind !== 'pi-package') return json({ ok: false, error: 'say what to install: kind "pi-package" or "skill-pack"' }, 400);
  if (!validSource(source)) return json({ ok: false, error: 'a pi package is named npm:<name>[@version], git:<repo> or an https GitHub URL' }, 400);
  const r = await pi(ctx, ['install', source], 300_000);
  if (r.code !== 0) return json({ ok: false, error: `pi install refused: ${(r.err || r.out).trim().slice(-400) || `exit ${r.code}`}` }, 502);
  const judged = await check(ctx);
  return json({ ok: true, source, said: (r.out + r.err).trim().split('\n').slice(-3), check: judged });
}

async function remove(ctx: HouseCtx, b: { kind?: string; source?: string }) {
  const source = String(b.source ?? '').trim();
  if (b.kind !== 'pi-package') return json({ ok: false, error: 'a skill pack is retired in the Skills room; only a pi package is removed here' }, 400);
  if (!validSource(source)) return json({ ok: false, error: 'that is not a package source' }, 400);
  const required = new Set(requiredPackages(ctx.root).map(packageName));
  if (required.has(packageName(source))) {
    return json({ ok: false, error: `${packageName(source)} is required by Ymir (.agents/harnesses/pi.yaml); removing it would remove a feature` }, 409);
  }
  const r = await pi(ctx, ['remove', source], 120_000);
  if (r.code !== 0) return json({ ok: false, error: `pi remove refused: ${(r.err || r.out).trim().slice(-400) || `exit ${r.code}`}` }, 502);
  return json({ ok: true, source, said: (r.out + r.err).trim().split('\n').slice(-3) });
}

export const room: Room = {
  id: 'plugins',
  label: 'Plugins',
  deck: 'pi packages · Ymir’s extensions · skill packs · a marketplace of public ones',
  routes: [
    { method: 'GET', path: '/api/house/plugins', does: 'installed pi packages (required marked), Ymir’s extensions, skill packs, the marketplace' },
    { method: 'POST', path: '/api/house/plugins/check', does: 'bin/seat/valknut-load.sh --check' },
    { method: 'POST', path: '/api/house/plugins/install', does: '{kind: pi-package|skill-pack, source} pi install, or the vendor road' },
    { method: 'POST', path: '/api/house/plugins/remove', does: '{kind: pi-package, source} pi remove; a required package is refused' },
  ],
  async handle(sub, req, _url, ctx) {
    if (req.method === 'GET') return sub === '' || sub === '/' ? json(await view(ctx)) : null;
    if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405);
    const refusal = ownWindowOnly(req, ctx.peer);
    if (refusal) return refusal;
    if (sub === '/check') return json(await check(ctx));
    if (sub === '/install') return install(ctx, await body(req));
    if (sub === '/remove') return remove(ctx, await body(req));
    return null;
  },
};
