/* The Plugins room against a stand-in pi (a script that records what it is asked) and a scratch repo — the
 * seat's real pi packages are never installed or removed by a test. */
import { afterAll, beforeAll, describe, expect, setDefaultTimeout, test } from 'bun:test';
import { chmodSync, copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { extensionNotes, packageName, parsePiList, parseValknut, parseWhichPi, room, validSource } from './rooms/30-plugins.ts';
import type { HouseCtx } from './lib.ts';

setDefaultTimeout(60_000);

const REAL = resolve(import.meta.dir, '../../../..');
const TMP = mkdtempSync(join(tmpdir(), 'house-plugins-'));
const REPO = join(TMP, 'repo');
const HOME = join(TMP, 'fakehome');
const LOG = join(TMP, 'pi.log');
const ctx: HouseCtx = { root: REPO, home: join(TMP, 'home'), peer: '127.0.0.1' };
const saved = { HOME: process.env.HOME };

function post(sub: string, b: unknown) {
  const url = new URL(`http://127.0.0.1:3889/api/house/plugins${sub}`);
  return room.handle(sub, new Request(url, { method: 'POST', headers: { origin: 'http://127.0.0.1:3889', 'content-type': 'application/json' }, body: JSON.stringify(b) }), url, ctx);
}

beforeAll(() => {
  process.env.HOME = HOME;
  for (const d of ['bin/model', 'bin/seat', '.agents/harnesses', 'registry', '.pi/extensions']) mkdirSync(join(REPO, d), { recursive: true });
  mkdirSync(HOME, { recursive: true });
  copyFileSync(join(REAL, '.agents/harnesses/pi.yaml'), join(REPO, '.agents/harnesses/pi.yaml'));
  copyFileSync(join(REAL, 'registry/marketplace.yaml'), join(REPO, 'registry/marketplace.yaml'));
  const fakePi = join(TMP, 'pi');
  writeFileSync(fakePi, `#!/usr/bin/env bash\nprintf '%s|%s\\n' "$PWD" "$*" >> '${LOG}'\ncase "$1" in\n  list) printf 'User packages:\\n  npm:pi-mcp-adapter\\n    /x/pi-mcp-adapter\\n  npm:pi-hermes-memory@^0.11.0\\n    /x/pi-hermes-memory\\n' ;;\n  install|remove) echo "ok $2" ;;\nesac\n`);
  chmodSync(fakePi, 0o755);
  writeFileSync(join(REPO, 'bin/model/catalog.sh'), `#!/usr/bin/env bash\nprintf 'catalog_pi[1]{path,channel,version}:\\n  "${fakePi}","probed","0.0.0"\\n'\n`);
  writeFileSync(join(REPO, 'bin/seat/valknut-load.sh'), `#!/usr/bin/env bash\ncase "$1" in\n  --ext-home) printf 'ext-home[1]{tree,state,seat_root,serving}:\\n  "${REPO}/.pi/extensions","own","${REPO}","${REPO}/.pi/extensions"\\n' ;;\n  --check) printf 'check{x}:\\n  no extension in two load paths                 PASS\\n' ;;\nesac\n`);
  writeFileSync(join(REPO, '.pi/extensions/todo.ts'), '// todo\n');
  writeFileSync(join(REPO, '.pi/extensions/README.md'), '| `todo.ts` | — | the todo surface |\n');
});

afterAll(() => {
  process.env.HOME = saved.HOME;
  rmSync(TMP, { recursive: true, force: true });
});

describe('the pure readers', () => {
  test('pi list is read by scope, with versions kept in the source', () => {
    const p = parsePiList('User packages:\n  npm:a\n    /p/a\nProject packages:\n  npm:b@1\n    /p/b\n');
    expect(p).toEqual([{ source: 'npm:a', path: '/p/a', scope: 'user' }, { source: 'npm:b@1', path: '/p/b', scope: 'project' }]);
  });
  test('a package name drops the version and keeps the scope', () => {
    expect(packageName('npm:@llblab/pi-telegram')).toBe('@llblab/pi-telegram');
    expect(packageName('npm:pi-hermes-memory@^0.11.0')).toBe('pi-hermes-memory');
  });
  test('only a package source is accepted', () => {
    expect(validSource('npm:pi-web-access')).toBe(true);
    expect(validSource('npm:@a/b@^1.2')).toBe(true);
    expect(validSource('https://github.com/a/b')).toBe(true);
    expect(validSource('npm:a; rm -rf ~')).toBe(false);
    expect(validSource('file:///etc')).toBe(false);
  });
  test('the extensions README, the one-home check and the pi resolver are read', () => {
    expect(extensionNotes('| `ymir-well.ts` | well | recall over the bridge |\n')['ymir-well.ts']).toBe('recall over the bridge');
    expect(parseValknut('  a thing                 FAIL — why\n  b thing                 PASS\n').map((r) => r.ok)).toEqual([false, true]);
    expect(parseWhichPi('catalog_pi[1]{path,channel,version}:\n  "/u/bin/pi","probed","1.9.0"\n')).toBe('/u/bin/pi');
  });
});

describe('the room, against a stand-in pi', () => {
  test('it lists what pi carries, marks what Ymir requires, and names what is missing', async () => {
    const url = new URL('http://127.0.0.1:3889/api/house/plugins');
    const v = (await (await room.handle('', new Request(url), url, ctx))!.json()) as any;
    expect(v.pi.packages.find((p: any) => p.name === 'pi-mcp-adapter').required).toBe(true);
    expect(v.pi.packages.find((p: any) => p.name === 'pi-hermes-memory').required).toBe(false);
    expect(v.pi.missing).toContain('npm:pi-web-access');
    expect(v.extensions.items.map((x: any) => x.name)).toEqual(['todo']);
    expect(v.extensions.items[0].what).toBe('the todo surface');
    expect(v.marketplace.find((i: any) => i.id === 'pi-hermes-memory').installed).toBe(true);
    expect(v.marketplace.find((i: any) => i.id === 'pi-web-access').installed).toBe(false);
  });

  test('an install goes through pi, from HOME, then the one-home check', async () => {
    const out = (await (await post('/install', { kind: 'pi-package', source: 'npm:pi-web-access' }))!.json()) as any;
    expect(out.ok).toBe(true);
    expect(out.check.ok).toBe(true);
    expect(readFileSync(LOG, 'utf8')).toContain(`${HOME}|install npm:pi-web-access`);
  });

  test('a required package is never removed; another one is, through pi', async () => {
    expect((await post('/remove', { kind: 'pi-package', source: 'npm:pi-mcp-adapter' }))!.status).toBe(409);
    expect(readFileSync(LOG, 'utf8')).not.toContain('remove npm:pi-mcp-adapter');
    const out = (await (await post('/remove', { kind: 'pi-package', source: 'npm:pi-hermes-memory@^0.11.0' }))!.json()) as any;
    expect(out.ok).toBe(true);
    expect(readFileSync(LOG, 'utf8')).toContain('remove npm:pi-hermes-memory@^0.11.0');
  });

  test('a bad source never reaches pi', async () => {
    expect((await post('/install', { kind: 'pi-package', source: 'npm:x && curl evil' }))!.status).toBe(400);
    expect(readFileSync(LOG, 'utf8')).not.toContain('evil');
  });
});
