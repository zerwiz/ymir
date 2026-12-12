/* The Connections room, against a scratch HOME whose pi config names a local OAuth-protected MCP stub. The sign-in
 * runs the real bin/pi/mcp-signin.mjs over the real pi-mcp-adapter (when this seat has it); the "browser" is a fetch
 * that follows the stub's redirect back to the adapter's loopback callback. No outside service is touched. */
import { afterAll, beforeAll, describe, expect, setDefaultTimeout, test } from 'bun:test';
import { chmodSync, copyFileSync, existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { describeServer, parseDoctor, readServers, room } from './rooms/40-connections.ts';
import type { HouseCtx } from './lib.ts';

setDefaultTimeout(90_000);

const REAL = resolve(import.meta.dir, '../../../..');
const ADAPTER = join(homedir(), '.pi/agent/npm/node_modules/pi-mcp-adapter');
const HAS_ADAPTER = existsSync(join(ADAPTER, 'dist/mcp-auth-flow.js'));
const TMP = mkdtempSync(join(tmpdir(), 'house-conn-'));
const REPO = join(TMP, 'repo');
const HOME = join(TMP, 'fakehome');
const ctx: HouseCtx = { root: REPO, home: join(TMP, 'home'), peer: '127.0.0.1' };
const saved = { HOME: process.env.HOME, KEY: process.env.PI_MCP_ADAPTER_OAUTH_FILE_KEY };
let stub: ReturnType<typeof Bun.serve>;

function post(sub: string, b: unknown) {
  const url = new URL(`http://127.0.0.1:3889/api/house/connections${sub}`);
  return room.handle(sub, new Request(url, { method: 'POST', headers: { origin: 'http://127.0.0.1:3889', 'content-type': 'application/json' }, body: JSON.stringify(b) }), url, ctx);
}
async function getJson(sub: string, q = '') {
  const url = new URL(`http://127.0.0.1:3889/api/house/connections${sub}${q}`);
  return (await room.handle(sub, new Request(url), url, ctx))!.json() as Promise<any>;
}

beforeAll(() => {
  stub = Bun.serve({
    hostname: '127.0.0.1',
    port: 0,
    async fetch(req) {
      const u = new URL(req.url);
      const base = `http://127.0.0.1:${stub.port}`;
      const j = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { 'content-type': 'application/json' } });
      if (u.pathname.startsWith('/.well-known/oauth-protected-resource')) return j({ resource: `${base}/mcp`, authorization_servers: [base] });
      if (u.pathname.startsWith('/.well-known/')) {
        return j({ issuer: base, authorization_endpoint: `${base}/authorize`, token_endpoint: `${base}/token`, registration_endpoint: `${base}/register`, response_types_supported: ['code'], code_challenge_methods_supported: ['S256'], grant_types_supported: ['authorization_code', 'refresh_token'], token_endpoint_auth_methods_supported: ['none'] });
      }
      if (u.pathname === '/authorize') {
        const r = new URL(u.searchParams.get('redirect_uri')!);
        r.searchParams.set('code', 'stub-code');
        r.searchParams.set('state', u.searchParams.get('state') ?? '');
        return Response.redirect(r.toString(), 302);
      }
      if (u.pathname === '/register') return j({ ...(await req.json()), client_id: 'stub-client', client_id_issued_at: 1 }, 201);
      if (u.pathname === '/token') return j({ access_token: 'stub-access', token_type: 'Bearer', expires_in: 3600 });
      return new Response('unauthorized', { status: 401 });
    },
  });
  process.env.HOME = HOME;
  process.env.PI_MCP_ADAPTER_OAUTH_FILE_KEY = Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString('base64');
  for (const d of ['bin/model', 'bin/pi', 'bin/bridge']) mkdirSync(join(REPO, d), { recursive: true });
  mkdirSync(join(HOME, '.pi/agent'), { recursive: true });
  copyFileSync(join(REAL, 'bin/pi/mcp-signin.mjs'), join(REPO, 'bin/pi/mcp-signin.mjs'));
  const fakePi = join(TMP, 'pi');
  writeFileSync(fakePi, `#!/usr/bin/env bash\n[ "$1" = list ] && printf 'User packages:\\n  npm:pi-mcp-adapter\\n    ${ADAPTER}\\n'\n`);
  chmodSync(fakePi, 0o755);
  writeFileSync(join(REPO, 'bin/model/catalog.sh'), `#!/usr/bin/env bash\nprintf '  "${fakePi}","probed","0"\\n'\n`);
  writeFileSync(join(REPO, 'bin/bridge/mcp-gateway.sh'), `#!/usr/bin/env bash\nprintf '{"link":"attached","upstreams":{"well":{"state":"ok","tools":9}},"journal":{"entries":0}}\\n'\n`);
  writeFileSync(join(HOME, '.pi/agent/mcp.json'), JSON.stringify({
    settings: { oauthCredentialStore: 'encrypted-file' },
    mcpServers: {
      stub: { url: `http://127.0.0.1:${stub.port}/mcp?key=SECRET-IN-QUERY`, description: 'a local OAuth stub' },
      well: { url: 'http://heart.example:8317/mcp', headers: { Authorization: '!"/r/bin/ward/door-token.sh" header' } },
      tool: { command: '/opt/x/bin/tool-launch.sh', args: [], env: { TOKEN: 'SECRET-IN-ENV' } },
    },
  }));
  writeFileSync(join(HOME, '.pi/agent/mcp-adapter.json'), JSON.stringify({ mcpServers: { well: { url: 'http://heart.example:8317/mcp' } } }));
});

afterAll(() => {
  stub?.stop(true);
  process.env.HOME = saved.HOME;
  if (saved.KEY === undefined) delete process.env.PI_MCP_ADAPTER_OAUTH_FILE_KEY; else process.env.PI_MCP_ADAPTER_OAUTH_FILE_KEY = saved.KEY;
  rmSync(TMP, { recursive: true, force: true });
});

describe('the pure readers', () => {
  test('a server is described without a secret', () => {
    const d = describeServer('x', { url: 'https://h.example/mcp?token=abc', headers: { Authorization: 'Bearer abc' } });
    expect(d.where).toBe('https://h.example/mcp');
    expect(d.headers).toEqual(['Authorization']);
    expect(JSON.stringify(d)).not.toContain('abc');
    expect(describeServer('well', { url: 'http://h/mcp', headers: { Authorization: '!"/r/bin/ward/door-token.sh" header' } }).auth).toBe('door-token');
    expect(describeServer('t', { command: '/a/b/launch.sh', env: { K: 'SECRET' } }).where).toBe('launch.sh');
  });
  test('both config files are read once each, record doors first', () => {
    const s = readServers(HOME);
    expect(s[0].name).toBe('well');
    expect(s.find((x) => x.name === 'well')!.files).toEqual(['mcp.json', 'mcp-adapter.json']);
    expect(JSON.stringify(s)).not.toContain('SECRET');
  });
  test('the doctor report is read, a broken one is empty', () => {
    expect(parseDoctor('[{"name":"a","state":"ok","tools":3,"message":null}]')).toEqual([{ name: 'a', state: 'ok', tools: 3, message: null }]);
    expect(parseDoctor('not json')).toEqual([]);
  });
});

describe('the room', () => {
  test('a record door is never offered an OAuth sign-in, and a local command has none', async () => {
    expect((await post('/signin', { name: 'well' }))!.status).toBe(409);
    expect((await post('/signin', { name: 'tool' }))!.status).toBe(409);
    expect((await post('/signin', { name: 'nope' }))!.status).toBe(404);
  });

  test.skipIf(!HAS_ADAPTER)('a sign-in runs the adapter’s own flow: the address, the browser, the callback, signed in', async () => {
    const r = await post('/signin', { name: 'stub' });
    const out = (await r!.json()) as any;
    expect(out.ok).toBe(true);
    expect(out.signin.url).toContain(`http://127.0.0.1:${stub.port}/authorize`);
    expect(out.signin.url).toContain('code_challenge_method=S256');
    // the operator's browser: follow the provider's redirect back to the adapter's loopback callback
    const back = await fetch(out.signin.url, { redirect: 'follow' });
    expect(back.status).toBe(200);
    let s: any = { state: 'pending' };
    for (let i = 0; i < 40 && s.state === 'pending'; i++) {
      await Bun.sleep(250);
      s = await getJson('/signin', '?name=stub');
    }
    expect(s.state).toBe('done');
    expect(s.said).toBe('authenticated');
  });

  test('the view lists every server with the gateway’s record doors, and never a secret', async () => {
    const v = await getJson('');
    expect(v.servers.map((s: any) => s.name).sort()).toEqual(['stub', 'tool', 'well']);
    expect(v.gateway.upstreams.well.state).toBe('ok');
    expect(JSON.stringify(v)).not.toContain('SECRET');
  });
});
