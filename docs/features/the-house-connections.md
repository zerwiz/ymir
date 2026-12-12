# Connections in the House gate — every MCP connection, and a sign-in button

## What it is

The Connections room (`#/house/connections` in Hlidskjalf) lists every MCP server the agents on this seat can
reach, says whether each one answers, and gives a **Sign in** button to a server that needs one.

| What | Read from |
|---|---|
| the servers | the config the agents read: `~/.pi/agent/mcp.json` and `~/.pi/agent/mcp-adapter.json` |
| their state | pi-mcp-adapter's own `doctor --json`, which connects to each server (about half a minute; it runs in the background and is remembered for two minutes) |
| the record doors | `bin/bridge/mcp-gateway.sh status --json`: well, bolthorn, skuld and snotra through this seat's gateway, and the writes waiting in its journal |

No secret is shown: a header appears by its name only, a URL without its query, a local command by its file name.

## The states

| Shown as | Means |
|---|---|
| *connected* | the server answered and listed its tools |
| *down* | it did not answer; the adapter's reason is under it |
| *needs a sign-in* | it wants an OAuth sign-in — a button is offered |
| *turned off* / *blocked* | disabled in the config / a project server not trusted |
| *checking…* / *not checked* | the doctor has not answered yet |

## Signing in

A server that signs in with OAuth and is *needs a sign-in* or *down* shows **Sign in to <name>**:

1. Press it. `bin/pi/mcp-signin.mjs` starts pi-mcp-adapter's own sign-in for that server (the same flow as
   `/mcp-auth <name>` in a pi session) and the page shows **Open <name>'s sign-in page**.
2. Open it and approve in your browser. The provider sends the browser back to the adapter's loopback
   callback on this machine.
3. The room notices, checks every connection again, and the server shows *connected*.

The adapter keeps the tokens in its own store (your keychain, or its encrypted file when the config asks for
it). Hlidskjalf never sees, prints or stores one.

**A record door is not an OAuth sign-in.** Its token is minted on the heart for this seat
(`bin/ward/door-token.sh issue <seat>`) and read by reference when an agent connects; the room says so beside
a record door that is down, instead of offering a button.

## The JSON routes

```
GET  /api/house/connections               {servers[{name, transport, where, auth, recordDoor, state, tools, message,
                                            canSignIn, signin}], checked, checking, gateway}
POST /api/house/connections/check         run the adapter's doctor now
POST /api/house/connections/signin        {name}  ->  {ok, signin: {state: pending|done|error, url}}
GET  /api/house/connections/signin?name=  how that sign-in is going
```

## From a terminal

```bash
node ~/.pi/agent/npm/node_modules/pi-mcp-adapter/cli.js doctor        # the same check
node bin/pi/mcp-signin.mjs <server> --adapter ~/.pi/agent/npm/node_modules/pi-mcp-adapter
bin/bridge/mcp-gateway.sh status
```

## If it does not work

- *"the sign-in gave no address within 30 s"* — the server's sign-in discovery did not answer; check its URL.
- *"OAuth … fails closed"* — on a machine with no unlocked keychain the adapter refuses to keep tokens in a
  plain file; set `settings.oauthCredentialStore: "encrypted-file"` with its key, as the adapter's docs say.
- A record door *down* while the others are connected — this seat's door token, or the heart; see
  `bin/fleet/fleet-ensure.sh doors`.

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 4): written with the room.
  Fix note: `docs/fixes/hlidskjalf/2026-12-11-the-house-connections-room.md`.
