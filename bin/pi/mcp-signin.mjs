#!/usr/bin/env node
/*
# card:
#   id: mcp-signin
#   does: start the sign-in of one OAuth MCP server through pi-mcp-adapter's own flow and print its URL
#   when: an MCP connection needs a sign-in; sign in to an MCP server; mcp-auth from the House gate
#   run: node bin/pi/mcp-signin.mjs <server> --adapter <dir>
#   effect: write, network
#   test: apps/hlidskjalf/server/house/connections.test.ts
# end card
*/
// mcp-signin.mjs — start the sign-in of one OAuth MCP server, through pi-mcp-adapter's own flow.
//
// WHY (plan 259 §15.9, track C item 4): an MCP connection that needs a sign-in said only "run /mcp-auth <name>
// in Pi". Hlidskjalf's House gate gives it a button. This door is the button's hand: it loads the adapter that
// pi already carries (never a second OAuth client), reads the server from the same config pi reads, starts the
// adapter's `authenticate` and prints the authorization URL as one JSON line, then waits for the browser to
// come back to the adapter's loopback callback and prints how it ended. The tokens land where the adapter
// keeps them; this door never sees, prints or stores one.
//
//   node bin/pi/mcp-signin.mjs <server> --adapter <pi-mcp-adapter dir> [--timeout <seconds>]
//
// stdout, one JSON object per line:
//   {"event":"url","server":"<name>","url":"<authorization URL>"}
//   {"event":"done","server":"<name>","status":"authenticated"}
//   {"event":"error","server":"<name>","error":"<sentence>"}
// Exit: 0 signed in · 1 failed or timed out · 2 usage.
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

const say = (o) => process.stdout.write(`${JSON.stringify(o)}\n`);
const args = process.argv.slice(2);
if (args[0] === '-h' || args[0] === '--help' || !args[0]) {
  process.stdout.write('mcp-signin.mjs — start the sign-in of one OAuth MCP server, through pi-mcp-adapter\'s own flow.\n');
  process.exit(args[0] ? 0 : 2);
}
const server = args[0];
const opt = (k, d) => {
  const i = args.indexOf(k);
  return i > 0 && args[i + 1] ? args[i + 1] : d;
};
const adapter = opt('--adapter', join(process.env.HOME ?? '', '.pi/agent/npm/node_modules/pi-mcp-adapter'));
const timeoutS = Number(opt('--timeout', '300')) || 300;

if (!/^[A-Za-z0-9._-]{1,64}$/.test(server)) {
  say({ event: 'error', server, error: 'a server name is letters, digits, dot, dash and underscore' });
  process.exit(2);
}
if (!existsSync(join(adapter, 'dist/mcp-auth-flow.js'))) {
  say({ event: 'error', server, error: `pi-mcp-adapter is not at ${adapter} (install it: pi install npm:pi-mcp-adapter)` });
  process.exit(1);
}

const load = (m) => import(pathToFileURL(join(adapter, 'dist', m)).href);
const timer = setTimeout(() => {
  say({ event: 'error', server, error: `no sign-in came back within ${timeoutS} s` });
  process.exit(1);
}, timeoutS * 1000);

try {
  const config = await load('config.js');
  const auth = await load('mcp-auth.js');
  const flow = await load('mcp-auth-flow.js');
  config.setPiMcpConfigEnabled?.(true);
  const cwd = process.env.HOME ?? process.cwd();
  const loaded = config.loadMcpConfigWithSources(undefined, cwd);
  const definition = loaded.config?.mcpServers?.[server];
  if (!definition) throw new Error(`no MCP server named ${server} in pi's config`);
  if (!definition.url) throw new Error(`${server} is a local command, not a remote server: it has no sign-in`);
  const s = loaded.config.settings ?? {};
  const authStorageOptions = auth.getAuthStorageOptions(s.oauthDir, cwd, s.oauthCredentialStore);
  const status = await flow.authenticate(server, definition.url, definition, {
    authStorageOptions,
    onAuthorizationUrl: (url) => say({ event: 'url', server, url }),
    // The operator's own window opens the URL; this door never starts a browser of its own.
    openAuthorizationUrl: () => {},
  });
  clearTimeout(timer);
  say({ event: 'done', server, status });
  process.exit(status === 'authenticated' ? 0 : 1);
} catch (e) {
  clearTimeout(timer);
  say({ event: 'error', server, error: String(e?.message ?? e).slice(0, 400) });
  process.exit(1);
}
