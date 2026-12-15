#!/usr/bin/env python3
"""go-proxy — the small door between a local Vexa and the OpenCode Go plan.

Go wants a stable `x-opencode-session` header and a real user agent on every chat call, and Vexa
cannot send them. This forwards the two dialects Vexa speaks, adds both, and swaps a local token for
the Go key, so Vexa never holds the Go key.

  /v1/messages, /v1/messages/count_tokens   -> <base>/anthropic/...
  /chat/completions, /v1/chat/completions   -> <base>/openai/v1/chat/completions
  /health                                   -> ok (no token, no upstream call)

Environment:
  VEXA_GO_PROXY_PORT        default 8327
  VEXA_GO_PROXY_HOST        default 127.0.0.1
  VEXA_GO_PROXY_NETWORK     a docker network: also listen on its gateway, so the stack reaches the
                            door (a host-only bridge address, never a LAN one)
  VEXA_GO_PROXY_TOKEN_FILE  required: callers present this as Bearer or x-api-key
  VEXA_GO_KEY_FILE          default ~/.pi/agent/auth.json (entry "opencode-go")
  VEXA_GO_BASE              default https://opencode.ai/inference/go
  VEXA_GO_MODEL             when set, every call is sent as this model
Nothing about a request or a key is logged beyond method, path and status.
"""
import hashlib
import hmac
import json
import os
import subprocess
import sys
import threading
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

UA = "ymir-vexa-go-proxy/1.0"
MAX_BODY = 32 * 1024 * 1024
ROUTES = {
    "/v1/messages": "/anthropic/v1/messages",
    "/v1/messages/count_tokens": "/anthropic/v1/messages/count_tokens",
    "/chat/completions": "/openai/v1/chat/completions",
    "/v1/chat/completions": "/openai/v1/chat/completions",
}
PASS_HEADERS = ("content-type", "accept", "anthropic-version", "anthropic-beta")


def go_key():
    path = os.environ.get("VEXA_GO_KEY_FILE") or os.path.expanduser("~/.pi/agent/auth.json")
    with open(path) as fh:
        return json.load(fh)["opencode-go"]["key"]


def session_id(headers, body):
    """One id per conversation: the caller's, else the harness's, else the conversation's opening."""
    given = headers.get("x-opencode-session")
    if given:
        return given
    meta = body.get("metadata") or {}
    if meta.get("user_id"):
        seed = str(meta["user_id"])
    else:
        msgs = body.get("messages") or []
        first = next((m for m in msgs if m.get("role") == "user"), None)
        seed = json.dumps([body.get("system"), first], sort_keys=True, default=str)
    return "vexa-" + hashlib.sha256(seed.encode()).hexdigest()[:24]


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    token = ""

    def log_message(self, fmt, *args):
        sys.stderr.write("go-proxy: %s\n" % (fmt % args))

    def reply(self, status, payload):
        data = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(data)))
        self.send_header("connection", "close")
        self.end_headers()
        self.wfile.write(data)
        self.close_connection = True

    def authorised(self):
        given = self.headers.get("x-api-key") or ""
        auth = self.headers.get("authorization") or ""
        if auth.lower().startswith("bearer "):
            given = auth[7:]
        return bool(self.token) and hmac.compare_digest(given.encode(), self.token.encode())

    def do_GET(self):
        if self.path == "/health":
            self.reply(200, {"ok": True})
        else:
            self.reply(404, {"error": "no such door"})

    def do_POST(self):
        route = ROUTES.get(self.path.split("?", 1)[0])
        if not route:
            return self.reply(404, {"error": "no such door"})
        if not self.authorised():
            return self.reply(401, {"error": "wrong or missing token"})
        try:
            length = int(self.headers.get("content-length") or 0)
            if not 0 < length <= MAX_BODY:
                raise ValueError
            body = json.loads(self.rfile.read(length))
            if not isinstance(body, dict):
                raise ValueError
        except ValueError:
            return self.reply(400, {"error": "a JSON object body is required"})
        session = session_id(self.headers, body)
        if os.environ.get("VEXA_GO_MODEL"):
            body["model"] = os.environ["VEXA_GO_MODEL"]
        headers = {k: self.headers[k] for k in PASS_HEADERS if self.headers.get(k)}
        try:
            headers.update({"authorization": "Bearer " + go_key(), "user-agent": UA,
                            "x-opencode-session": session})
        except (OSError, KeyError, ValueError):
            return self.reply(502, {"error": "no Go key to read"})
        base = os.environ.get("VEXA_GO_BASE", "https://opencode.ai/inference/go").rstrip("/")
        request = urllib.request.Request(base + route, json.dumps(body).encode(), headers)
        try:
            upstream = urllib.request.urlopen(request, timeout=600)
        except urllib.error.HTTPError as err:
            upstream = err
        except Exception as err:  # unreachable or timed out: name the kind, never the address
            return self.reply(502, {"error": "upstream unreachable: " + type(err).__name__})
        with upstream:
            self.send_response(upstream.status if hasattr(upstream, "status") else upstream.code)
            self.send_header("content-type", upstream.headers.get("content-type", "application/json"))
            self.send_header("connection", "close")
            self.end_headers()
            self.close_connection = True
            try:
                while True:
                    chunk = upstream.read1(65536)
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                pass


def network_gateway(network):
    out = subprocess.run(["docker", "network", "inspect", network, "--format",
                          "{{(index .IPAM.Config 0).Gateway}}"], capture_output=True, text=True, timeout=30)
    gateway = out.stdout.strip()
    if out.returncode or not gateway:
        raise SystemExit(f"go-proxy: cannot read the gateway of docker network {network}")
    return gateway


def main():
    token_file = os.environ.get("VEXA_GO_PROXY_TOKEN_FILE", "")
    try:
        with open(token_file) as fh:
            Handler.token = fh.read().strip()
    except OSError:
        pass
    if not Handler.token:
        raise SystemExit("go-proxy: VEXA_GO_PROXY_TOKEN_FILE must name a file holding a token")
    port = int(os.environ.get("VEXA_GO_PROXY_PORT", "8327"))
    hosts = [os.environ.get("VEXA_GO_PROXY_HOST", "127.0.0.1")]
    if os.environ.get("VEXA_GO_PROXY_NETWORK"):
        hosts.append(network_gateway(os.environ["VEXA_GO_PROXY_NETWORK"]))
    servers = [ThreadingHTTPServer((host, port), Handler) for host in hosts]
    for server in servers[1:]:
        threading.Thread(target=server.serve_forever, daemon=True).start()
    print(f"go-proxy: listening on {len(servers)} address(es), port {port}", flush=True)
    servers[0].serve_forever()


if __name__ == "__main__":
    main()
