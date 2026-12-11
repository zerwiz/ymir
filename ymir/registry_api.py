"""`ymir registry serve` — the index over HTTP, read-only, on loopback.

    GET /registry                  the whole index
    GET /registry?kind=door&q=…    its rows narrowed
    GET /health                    is an index there, and how old

It binds loopback only and asks for no credential itself. Another machine reaches it through the
token ward (bin/ward/door_ward.py, port + 20000), which refuses a request without a seat's bearer
token. A browser page can reach loopback, so a request that carries an Origin, or that names a host
other than this machine or the heart (DNS rebinding), is refused.
"""
from __future__ import annotations

import json
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from ymir import registry
from ymir.errors import YmirError
from ymir.resolve import LOOPBACK, Resolver


def server(r: Resolver, port: int) -> ThreadingHTTPServer:
    fleet = r.fleet()
    names = {"127.0.0.1", "localhost", "::1", fleet.hostname, fleet.heart.lower(), fleet.tailnet(fleet.heart).lower()}
    names.discard("")

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            host = urllib.parse.urlsplit("//" + self.headers.get("host", "")).hostname or ""
            if self.headers.get("origin") or host not in names:
                return self.reply(403, {"error": "only a local program, or the token ward, may ask this door"})
            url = urllib.parse.urlsplit(self.path)
            if url.path not in ("/registry", "/health"):
                return self.reply(404, {"error": "ask /registry or /health"})
            try:
                index = registry._local(r)
            except YmirError as error:
                return self.reply(503, {"error": str(error)})
            if index is None:
                return self.reply(503, {"error": "no index written yet: ymir registry write"})
            if url.path == "/health":
                return self.reply(200, {"ok": True, "age_seconds": int(time.time()) - index.get("generated_at", 0)})
            query = urllib.parse.parse_qs(url.query)
            kind = (query.get("kind") or [""])[0]
            if kind and not registry.kind_of(kind):
                return self.reply(400, {"error": f"kind is one of: {', '.join(registry.KINDS)}"})
            rows = registry.select(index, registry.kind_of(kind) if kind else "", (query.get("q") or [""])[0])
            return self.reply(200, {**index, "rows": rows})

        def reply(self, status: int, body: dict) -> None:
            payload = json.dumps(body).encode()
            self.send_response(status)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(payload)))
            self.send_header("cache-control", "no-store")
            self.end_headers()
            self.wfile.write(payload)

        def log_message(self, *args):
            pass

    try:
        return ThreadingHTTPServer((LOOPBACK, port), Handler)
    except OSError as error:
        raise YmirError(f"port {port} cannot be opened ({error}). Set YMIR_REGISTRY_PORT, or stop its holder.") from error


def serve(r: Resolver) -> int:
    port = r.port("registry")
    with server(r, port) as door:
        print(f"registry: read-only on {LOOPBACK}:{port}", flush=True)
        try:
            door.serve_forever()
        except KeyboardInterrupt:
            pass
    return 0
