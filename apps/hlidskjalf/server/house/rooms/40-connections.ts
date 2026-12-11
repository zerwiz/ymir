/* The Connections room — every MCP connection an agent on this seat has, its state, and a sign-in button.
 *
 * What is read, and from where (never a second list):
 *   the servers      the config pi reads: ~/.pi/agent/mcp.json and ~/.pi/agent/mcp-adapter.json. A header's NAME is
 *                    shown, never its value; a URL is shown without its query.
 *   their state      pi-mcp-adapter's own `doctor --json` (it connects to each server; about 25 s, so it is run in the
 *                    background and remembered): ok · failed · needs-auth · disabled · blocked.
 *   the record doors bin/bridge/mcp-gateway.sh status --json — the four doors of the record (well, bolthorn, skuld,
 *                    snotra), this seat's gateway and its journal (plan 405).
 *
 * The sign-in: a server that needs one gets a button. bin/pi/mcp-signin.mjs runs the adapter's OWN OAuth flow and
 * prints the authorization URL; the page opens it in the operator's browser, the browser comes back to the adapter's
 * loopback callback, and the adapter keeps the tokens. A record door's token is not an OAuth sign-in: it is minted
 * on the heart (bin/ward/door-token.sh issue <seat>), and the room says so instead of offering a button.
 *
 *   GET  /api/house/connections               servers with state, record doors, the gateway, the last check
 *   POST /api/house/connections/check         run doctor now
 *   POST /api/house/connections/signin        {name}  start a sign-in; answers the authorization URL
 *   GET  /api/house/connections/signin?name=  how that sign-in is going (pending · done · error)
 */
import { spawn } from 'node:child_process';
import { join } from 'node:path';
import { body, door, json, ownWindowOnly, readText, run, type HouseCtx, type Room } from '../lib.ts';
import { parsePiList, pi } from './30-plugins.ts';

export const RECORD_DOORS = ['well', 'bolthorn', 'skuld', 'snotra'];

export interface McpServer {
  name: string;
  transport: 'remote' | 'local';
  where: string;
  description: string;
  headers: string[];
  auth: 'door-token' | 'header' | 'oauth' | 'none';
  recordDoor: boolean;
  files: string[];
}

/** One server, described without a secret: header names only, a URL without its query, a command's name only. */
export function describeServer(name: string, def: Record<string, unknown>): Omit<McpServer, 'files'> {
  const headers = def.headers && typeof def.headers === 'object' ? Object.keys(def.headers as object) : [];
  const auth0 = def.headers && typeof def.headers === 'object' ? String((def.headers as Record<string, unknown>).Authorization ?? '') : '';
  const url = typeof def.url === 'string' ? def.url : '';
  let where = '';
  if (url) {
    try {
      const u = new URL(url);
      where = `${u.protocol}//${u.host}${u.pathname}`;
    } catch {
      where = 'an unreadable URL';
    }
  } else {
    const cmd = String(def.command ?? '');
    const args = Array.isArray(def.args) ? (def.args as unknown[]).map(String) : [];
    const shown = [cmd, ...args].find((a) => /[\\/]/.test(a)) ?? cmd;
    where = shown.split('/').pop() || cmd || 'no command';
  }
  const auth: McpServer['auth'] = !url
    ? 'none'
    : auth0.startsWith('!') && /door-token/.test(auth0)
      ? 'door-token'
      : headers.some((h) => h.toLowerCase() === 'authorization')
        ? 'header'
        : 'oauth';
  return {
    name,
    transport: url ? 'remote' : 'local',
    where,
    description: String(def.description ?? '').slice(0, 200),
    headers,
    auth,
    recordDoor: RECORD_DOORS.includes(name),
  };
}

export function readServers(home: string): McpServer[] {
  const by = new Map<string, McpServer>();
  for (const file of ['mcp.json', 'mcp-adapter.json']) {
    let d: { mcpServers?: Record<string, Record<string, unknown>> } = {};
    try {
      d = JSON.parse(readText(join(home, '.pi/agent', file)) || '{}');
    } catch {
      continue;
    }
    for (const [name, def] of Object.entries(d.mcpServers ?? {})) {
      const cur = by.get(name);
      if (cur) cur.files.push(file);
      else by.set(name, { ...describeServer(name, def ?? {}), files: [file] });
    }
  }
  return [...by.values()].sort((a, b) => Number(b.recordDoor) - Number(a.recordDoor) || a.name.localeCompare(b.name));
}

export interface DoctorRow {
  name: string;
  state: string;
  tools: number | null;
  message: string | null;
}

export function parseDoctor(text: string): DoctorRow[] {
  try {
    const rows = JSON.parse(text) as DoctorRow[];
    return Array.isArray(rows) ? rows.map((r) => ({ name: r.name, state: r.state, tools: r.tools ?? null, message: r.message ?? null })) : [];
  } catch {
    return [];
  }
}

/** node for the adapter and the sign-in door: the one on PATH, else the runtime this gate runs on. */
function nodeBin(): string {
  return Bun.which('node') ?? process.execPath;
}

/* ---- the adapter, found through pi's own package list ------------------------------------------------- */
async function adapterDir(ctx: HouseCtx): Promise<string> {
  const r = await pi(ctx, ['list'], 60_000);
  const hit = parsePiList(r.out).find((p) => /(^|:)pi-mcp-adapter(@|$)/.test(p.source));
  return hit?.path || join(process.env.HOME ?? '', '.pi/agent/npm/node_modules/pi-mcp-adapter');
}

/* ---- the state: doctor in the background, remembered ----------------------------------------------------- */
const DOCTOR_TTL_MS = 2 * 60_000;
let doctor: { at: string; rows: DoctorRow[]; error: string | null } | null = null;
let doctorRun: Promise<void> | null = null;

function runDoctor(ctx: HouseCtx): Promise<void> {
  doctorRun ??= (async () => {
    try {
      const dir = await adapterDir(ctx);
      const r = await run([nodeBin(), join(dir, 'cli.js'), 'doctor', '--json'], {
        cwd: process.env.HOME || ctx.home, timeoutMs: 120_000,
      });
      const rows = parseDoctor(r.out);
      doctor = { at: new Date().toISOString(), rows, error: rows.length ? null : (r.err || r.out).trim().slice(0, 300) || `doctor exited ${r.code}` };
    } finally {
      doctorRun = null;
    }
  })();
  return doctorRun;
}

let gateway: { at: number; value: unknown } | null = null;

async function readGateway(ctx: HouseCtx) {
  if (gateway && Date.now() - gateway.at < 30_000) return gateway.value;
  const r = await run(['bash', door(ctx, 'bin/bridge/mcp-gateway.sh'), 'status', '--json'], { cwd: ctx.root, timeoutMs: 30_000, env: { YMIR_HOME: ctx.home } });
  let value: unknown;
  try {
    value = JSON.parse(r.out);
  } catch {
    value = { error: (r.err || r.out).trim().slice(0, 300) || 'the gateway did not answer' };
  }
  gateway = { at: Date.now(), value };
  return value;
}

/* ---- sign-ins in flight ------------------------------------------------------------------------------------ */
interface SignIn {
  name: string;
  started: string;
  state: 'pending' | 'done' | 'error';
  url: string;
  said: string;
}
const signins = new Map<string, SignIn>();

function startSignIn(ctx: HouseCtx, name: string, adapter: string): Promise<SignIn> {
  const s: SignIn = { name, started: new Date().toISOString(), state: 'pending', url: '', said: '' };
  signins.set(name, s);
  return new Promise((resolve) => {
    const child = spawn(nodeBin(), [door(ctx, 'bin/pi/mcp-signin.mjs'), name, '--adapter', adapter, '--timeout', '600'], {
      cwd: process.env.HOME || ctx.home, stdio: ['ignore', 'pipe', 'pipe'],
    });
    let buf = '';
    let answered = false;
    const answer = () => {
      if (!answered) {
        answered = true;
        resolve(s);
      }
    };
    child.stdout.on('data', (d: Buffer) => {
      buf += d.toString();
      let i;
      while ((i = buf.indexOf('\n')) >= 0) {
        const line = buf.slice(0, i);
        buf = buf.slice(i + 1);
        try {
          const ev = JSON.parse(line) as { event: string; url?: string; status?: string; error?: string };
          if (ev.event === 'url' && ev.url) s.url = ev.url;
          if (ev.event === 'done') { s.state = ev.status === 'authenticated' ? 'done' : 'error'; s.said = ev.status ?? ''; }
          if (ev.event === 'error') { s.state = 'error'; s.said = ev.error ?? 'failed'; }
          if (ev.event !== 'url' || ev.url) answer();
        } catch { /* not a line of ours */ }
      }
    });
    child.on('exit', () => {
      if (s.state === 'pending') { s.state = 'error'; s.said ||= 'the sign-in ended without an answer'; }
      doctor = null; // the next read asks again
      answer();
    });
    setTimeout(answer, 30_000);
  });
}

/* ---- the routes ---------------------------------------------------------------------------------------------- */
async function view(ctx: HouseCtx) {
  const home = process.env.HOME ?? '';
  const servers = readServers(home);
  const stale = !doctor || Date.now() - Date.parse(doctor.at) > DOCTOR_TTL_MS;
  if (stale && !doctorRun) void runDoctor(ctx);
  const states = new Map((doctor?.rows ?? []).map((r) => [r.name, r]));
  return {
    doc: 'docs/features/the-house-connections.md',
    servers: servers.map((s) => {
      const st = states.get(s.name);
      return {
        ...s,
        state: st?.state ?? (doctor ? 'not-checked' : 'checking'),
        tools: st?.tools ?? null,
        message: st?.message ?? null,
        signin: signins.get(s.name) ?? null,
        canSignIn: s.auth === 'oauth' && (st?.state === 'needs-auth' || st?.state === 'failed'),
      };
    }),
    checked: doctor ? { at: doctor.at, error: doctor.error } : null,
    checking: Boolean(doctorRun),
    gateway: await readGateway(ctx),
  };
}

export const room: Room = {
  id: 'connections',
  label: 'Connections',
  deck: 'Every MCP connection · its state · sign in where one is needed',
  routes: [
    { method: 'GET', path: '/api/house/connections', does: 'servers (no secret) with state from the adapter’s doctor, the record doors, the gateway' },
    { method: 'POST', path: '/api/house/connections/check', does: 'run pi-mcp-adapter doctor now' },
    { method: 'POST', path: '/api/house/connections/signin', does: '{name} start the adapter’s own OAuth sign-in; answers the authorization URL' },
    { method: 'GET', path: '/api/house/connections/signin?name=', does: 'how a sign-in is going' },
  ],
  async handle(sub, req, url, ctx) {
    if (req.method === 'GET') {
      if (sub === '' || sub === '/') return json(await view(ctx));
      if (sub === '/signin') return json(signins.get(url.searchParams.get('name') ?? '') ?? { state: 'none' });
      return null;
    }
    if (req.method !== 'POST') return json({ error: 'method not allowed' }, 405);
    const refusal = ownWindowOnly(req, ctx.peer);
    if (refusal) return refusal;
    if (sub === '/check') {
      await runDoctor(ctx);
      return json({ ok: true, checked: doctor });
    }
    if (sub === '/signin') {
      const { name } = await body<{ name?: string }>(req);
      const server = readServers(process.env.HOME ?? '').find((s) => s.name === name);
      if (!server) return json({ ok: false, error: `no MCP server named ${name ?? '(nothing)'} on this seat` }, 404);
      if (server.auth === 'door-token') {
        return json({ ok: false, error: `${server.name} is a record door: its token is minted on the heart (bin/ward/door-token.sh issue <this seat>), not signed in here` }, 409);
      }
      if (server.auth !== 'oauth') return json({ ok: false, error: `${server.name} does not sign in with OAuth (${server.transport === 'local' ? 'a local command' : 'its header is set in the config'})` }, 409);
      const s = await startSignIn(ctx, server.name, await adapterDir(ctx));
      if (s.state === 'error') return json({ ok: false, error: s.said, signin: s }, 502);
      if (!s.url && s.state !== 'done') return json({ ok: false, error: 'the sign-in gave no address within 30 s', signin: s }, 504);
      return json({ ok: true, signin: s });
    }
    return null;
  },
};
