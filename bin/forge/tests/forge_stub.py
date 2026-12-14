#!/usr/bin/env python3
"""forge_stub.py — a stub Forgejo API on a loopback port, for test_forge.sh. Prints its port, logs writes."""
import json
import sys
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LOG = sys.argv[1]
R = "/api/v1/repos/acme/app"
SHA = "a" * 40


def pr(n, head, base):
    return {"number": n, "title": f"feat: {head}", "body": "what it does", "state": "open", "merged": False,
            "mergeable": True, "draft": False, "html_url": f"https://forge.invalid/acme/app/pulls/{n}",
            "user": {"login": "boss"}, "labels": [], "merge_commit_sha": None,
            "head": {"ref": head, "sha": SHA, "repo_id": 1}, "base": {"ref": base, "sha": "b" * 40, "repo_id": 1}}


PRS = {1: pr(1, "eindri/one", "main"), 2: pr(2, "eindri/two", "eindri/one")}
COMMENTS = [{"user": {"login": "judge"}, "body": "APPROVE", "created_at": "2026-01-01T00:00:00Z"}]
STATUSES = [{"id": 1, "context": "ci", "status": "failure", "created_at": "2026-01-01T00:00:00Z"},
            {"id": 2, "context": "ci", "status": "success", "created_at": "2026-01-01T00:01:00Z"}]


class Stub(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, code, data):
        body = json.dumps(data).encode()
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def handle_any(self):
        url = urllib.parse.urlsplit(self.path)
        page = int(dict(urllib.parse.parse_qsl(url.query)).get("page", 1))
        data = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"null")
        if self.headers.get("Authorization") != "token stub-token":
            return self.send(401, {"message": "bad token"})
        if self.command != "GET":
            with open(LOG, "a") as fh:
                fh.write(f"{self.command} {url.path} {json.dumps(data, sort_keys=True)}\n")
        path = url.path

        def rows(items):
            self.send(200, items if page == 1 else [])

        if path == "/api/v1/user":
            return self.send(200, {"login": "boss"})
        if path == R:
            return self.send(200, {"full_name": "acme/app", "private": True, "default_branch": "main",
                                   "permissions": {"push": True}})
        if path == R + "/pulls" and self.command == "GET":
            return rows(list(PRS.values()))
        if path == R + "/pulls" and self.command == "POST":
            return self.send(201, pr(3, data["head"], data["base"]))
        if path == R + f"/commits/{SHA}/statuses":
            return rows(STATUSES)
        if path == R + "/issues/1/comments":
            if self.command == "GET":
                return rows(COMMENTS)
            return self.send(201, {"html_url": "https://forge.invalid/acme/app/pulls/1#issuecomment-9"})
        if path == R + "/pulls/1/merge":
            PRS[1].update(merged=True, state="closed", merge_commit_sha="c" * 40)
            return self.send(200, {})
        for n, p in PRS.items():
            if path == R + f"/pulls/{n}":
                if self.command == "PATCH" and "base" in data:
                    p["base"]["ref"] = data["base"]
                return self.send(200, p)
        self.send(404, {"message": "not found " + path})

    do_GET = do_POST = do_PATCH = handle_any


server = ThreadingHTTPServer(("127.0.0.1", 0), Stub)
print(server.server_address[1], flush=True)
server.serve_forever()
