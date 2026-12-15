#!/usr/bin/env python3
"""The model door and the calendar mirror beside a local Vexa, against stand-ins. No network, no docker."""
import importlib.util
import json
import os
import sys
import tempfile
import threading
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent / "services" / "vexa"
FAILED = []


def load(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), HERE / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def check(what, ok):
    print(("ok   " if ok else "FAIL ") + what)
    if not ok:
        FAILED.append(what)


class Upstream(BaseHTTPRequestHandler):
    seen = []

    def log_message(self, *args):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["content-length"])))
        Upstream.seen.append((self.path, {k.lower(): v for k, v in self.headers.items()}, body))
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.end_headers()
        self.wfile.write(b"data: one\n\ndata: two\n\n")


def serve(handler):
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server, f"http://127.0.0.1:{server.server_port}"


def post(url, body, headers):
    request = urllib.request.Request(url, json.dumps(body).encode(), {"content-type": "application/json", **headers})
    try:
        with urllib.request.urlopen(request, timeout=10) as reply:
            return reply.status, reply.read()
    except urllib.error.HTTPError as err:
        return err.code, err.read()


def proxy_checks(tmp):
    proxy = load("go-proxy")
    door_script = tmp / "vault-door.sh"
    door_script.write_text('[ "$1 $2 $3 $4" = "get secrets/platform.env OPENCODE_GO_API_KEY --out" ] && echo go-key-stand-in > "$5"\n')
    upstream, base = serve(Upstream)
    os.environ.update(YMIR_VAULT_DOOR=str(door_script), OPENCODE_GO_ANTHROPIC_URL=base + "/anthropic")
    os.environ.pop("OPENCODE_GO_API_KEY", None)
    os.environ.pop("VEXA_GO_MODEL", None)
    proxy.Handler.token = "local-token"
    proxy.Handler.log_message = lambda *args: None
    door, url = serve(proxy.Handler)
    ask = {"model": "m", "system": "s", "messages": [{"role": "user", "content": "hello"}]}

    check("no token is refused", post(url + "/v1/messages", ask, {})[0] == 401)
    check("a wrong token is refused", post(url + "/v1/messages", ask, {"x-api-key": "nope"})[0] == 401)
    check("an unknown path is refused", post(url + "/v1/other", ask, {"x-api-key": "local-token"})[0] == 404)
    check("nothing refused reaches the provider", not Upstream.seen)

    status, data = post(url + "/v1/messages", ask, {"authorization": "Bearer local-token"})
    path, headers, _ = Upstream.seen[-1]
    check("a harness call goes to the Anthropic route", status == 200 and path == "/anthropic/v1/messages")
    check("the stream comes back whole", data == b"data: one\n\ndata: two\n\n")
    check("the Go key replaces the local token", headers["authorization"] == "Bearer go-key-stand-in")
    check("a named user agent is sent", headers["user-agent"].startswith("ymir-"))
    first = headers["x-opencode-session"]

    ask["messages"] += [{"role": "assistant", "content": "hi"}, {"role": "user", "content": "more"}]
    post(url + "/v1/messages", ask, {"x-api-key": "local-token"})
    check("one conversation keeps one session id", Upstream.seen[-1][1]["x-opencode-session"] == first)
    post(url + "/chat/completions", {"model": "m", "messages": [{"role": "user", "content": "other"}]},
         {"x-api-key": "local-token"})
    check("a completion goes to the OpenAI route", Upstream.seen[-1][0] == "/openai/v1/chat/completions")
    check("another conversation gets another id", Upstream.seen[-1][1]["x-opencode-session"] != first)
    post(url + "/v1/messages", ask, {"x-api-key": "local-token", "x-opencode-session": "given"})
    check("the caller's session id is kept", Upstream.seen[-1][1]["x-opencode-session"] == "given")
    os.environ["VEXA_GO_MODEL"] = "chosen"
    post(url + "/v1/messages", ask, {"x-api-key": "local-token"})
    check("the chosen model is sent for every call", Upstream.seen[-1][2]["model"] == "chosen")
    door.shutdown(), upstream.shutdown()


class FakeVexa:
    def __init__(self):
        self.rows, self.calls, self.next = {}, [], 1

    def meetings(self):
        return dict(self.rows)

    def call(self, method, path, body=None):
        self.calls.append((method, path, body))
        if method == "POST":
            self.rows[self.next] = {"id": self.next, "status": "scheduled", **body}
            self.next += 1
            return 201, self.rows[self.next - 1]
        mid = int(path.rsplit("/", 1)[1])
        if method == "PATCH":
            self.rows[mid].update(body)
            return 200, self.rows[mid]
        del self.rows[mid]
        return 204, {}


def mirror_checks():
    mirror = load("calendar-mirror")
    day = 86400000

    def event(title, days, url, platform="google_meet", status="confirmed", all_day=False):
        return {"summary": title, "start_ms": days * day, "end_ms": days * day + 1, "status": status,
                "all_day": all_day, "conference_type": platform, "conference_url": url}

    rows = mirror.wanted([event("next", 1, "a"), event("later", 2, "a"), event("zoom", 3, "b", "zoom"),
                          event("no link", 1, "", ""), event("off", 1, "c", status="cancelled"),
                          event("past", -1, "d"), event("far", 99, "e"), event("holiday", 1, "f", all_day=True)],
                         0, 30)
    check("only upcoming linked meetings, one per room",
          sorted(rows) == ["a", "b"] and rows["a"]["title"] == "next")
    vexa, state = FakeVexa(), {}
    counts = mirror.mirror(vexa, rows, state)
    check("each is planned once", counts["created"] == 2 and len(vexa.rows) == 2)
    check("auto-join is off on every new row", all(r["auto_join"] is False for r in vexa.rows.values()))
    vexa.calls.clear()
    mirror.mirror(vexa, rows, state)
    check("a second run changes nothing", not vexa.calls)
    moved = {**rows, "a": {**rows["a"], "title": "renamed"}}
    mirror.mirror(vexa, moved, state)
    check("an update never sends auto_join", vexa.calls[-1][0] == "PATCH" and "auto_join" not in vexa.calls[-1][2])
    vexa.rows[state["b"]["id"]]["status"] = "completed"
    vexa.calls.clear()
    mirror.mirror(vexa, {}, state)
    deleted = [c[1] for c in vexa.calls if c[0] == "DELETE"]
    check("a held meeting is never deleted (its transcript goes with it)", len(deleted) == 1 and len(vexa.rows) == 1)
    check("nothing is left to own", not state)


with tempfile.TemporaryDirectory() as tmpdir:
    proxy_checks(Path(tmpdir))
mirror_checks()
sys.exit(1 if FAILED else 0)
