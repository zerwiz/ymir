#!/usr/bin/env python3
"""go-proxy — the small door between a local Vexa and the OpenCode Go plan.

Go wants a stable `x-opencode-session` header and a real user agent on every chat call, and Vexa
cannot send them. This forwards the two dialects Vexa speaks, adds both, and swaps a local token for
the Go key, so Vexa never holds the Go key.

  /v1/messages, /v1/messages/count_tokens   -> <Go Anthropic URL>/...
  /chat/completions, /v1/chat/completions   -> <its sibling>/openai/v1/chat/completions
  /health                                   -> ok (no token, no upstream call)

Environment (vexa-services.sh writes it into the unit):
  VEXA_GO_PROXY_PORT         required
  VEXA_GO_PROXY_HOST         default 127.0.0.1
  VEXA_GO_PROXY_NETWORK      a docker network: also listen on its gateway, so the stack reaches the
                             door (a host-only bridge address, never a LAN one)
  VEXA_GO_PROXY_TOKEN_FILE   required: callers present this as Bearer or x-api-key
  OPENCODE_GO_ANTHROPIC_URL  required: the Go plan's Anthropic-compatible door
  OPENCODE_GO_API_KEY        the Go key; unset, it is asked of the vault door
  YMIR_VAULT_DOOR            bin/vault/hodd.sh, asked, with --out, for secrets/platform.env OPENCODE_GO_API_KEY
  VEXA_GO_MODEL              when set, every call is sent as this model
Nothing about a request or a key is logged beyond method, path and status.
"""
import hashlib
import hmac
import json
import os
import subprocess
import sys
import tempfile
import threading
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

UA = "ymir-vexa-go-proxy/1.0"
MAX_BODY = 32 * 1024 * 1024
ANTHROPIC_ROUTES = ("/v1/messages", "/v1/messages/count_tokens")
OPENAI_ROUTES = ("/chat/completions", "/v1/chat/completions")
PASS_HEADERS = ("content-type", "accept", "anthropic-version", "anthropic-beta")


KEY_CACHE = {}


def go_key():
    """The key from the environment, else from the vault door; kept until the provider refuses it."""
    if not KEY_CACHE.get("key"):
        key = os.environ.get("OPENCODE_GO_API_KEY", "")
        door = os.environ.get("YMIR_VAULT_DOOR", "")
        if not key and door:
            # the door prints no value (P-0105): it writes the one value to a private file
            fd, path = tempfile.mkstemp(prefix="go-key-")
            os.close(fd)
            try:
                out = subprocess.run(["bash", door, "get", "secrets/platform.env", "OPENCODE_GO_API_KEY",
                                      "--out", path], capture_output=True, text=True, timeout=60)
                if not out.returncode:
                    with open(path) as fh:
                        key = fh.read().strip()
            finally:
                os.unlink(path)
        if not key:
            raise KeyError("OPENCODE_GO_API_KEY")
        KEY_CACHE["key"] = key
    return KEY_CACHE["key"]


def upstream_url(path):
    base = os.environ["OPENCODE_GO_ANTHROPIC_URL"].rstrip("/")
    if path in ANTHROPIC_ROUTES:
        return base + path
    return base.removesuffix("/anthropic") + "/openai/v1/chat/completions"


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
        route = self.path.split("?", 1)[0]
        if route not in ANTHROPIC_ROUTES + OPENAI_ROUTES:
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
        except (OSError, KeyError, ValueError, subprocess.SubprocessError):
            return self.reply(502, {"error": "no Go key to read"})
        request = urllib.request.Request(upstream_url(route), json.dumps(body).encode(), headers)
        try:
            upstream = urllib.request.urlopen(request, timeout=600)
        except urllib.error.HTTPError as err:
            if err.code in (401, 403):
                KEY_CACHE.clear()  # a rotated key is read again on the next call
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
    missing = [k for k in ("VEXA_GO_PROXY_PORT", "OPENCODE_GO_ANTHROPIC_URL") if not os.environ.get(k)]
    if missing:
        raise SystemExit("go-proxy: not set: " + ", ".join(missing) + " (vexa-services.sh install writes them)")
    port = int(os.environ["VEXA_GO_PROXY_PORT"])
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
