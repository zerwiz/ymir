"""Shared fixtures: a seat that is not this one. Nothing here reads the real home."""
from __future__ import annotations

import json
import os
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest

from ymir.resolve import Resolver


def write(path: Path, text: str, mode: int = 0o644) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    path.chmod(mode)
    return path


def git(cwd: Path, *args: str) -> str:
    env = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@ymir.local",
               GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@ymir.local",
               GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_SYSTEM=os.devnull)
    done = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, env=env, check=True)
    return done.stdout.strip()


def make_tree(path: Path) -> Path:
    """A directory that carries the repository markers."""
    (path / ".pi").mkdir(parents=True, exist_ok=True)
    (path / "RULES").mkdir(exist_ok=True)
    (path / "bin").mkdir(exist_ok=True)
    return path


@pytest.fixture
def user_home(tmp_path: Path) -> Path:
    path = tmp_path / "user"
    path.mkdir()
    return path


@pytest.fixture
def seat(tmp_path: Path, user_home: Path):
    """Build a Resolver over an isolated environment; keyword arguments become env vars."""
    tree = make_tree(tmp_path / "tree")

    def build(*, hostname: str = "alpha", system: str = "Linux", **env: str) -> Resolver:
        base = {"HOME": str(user_home), "PATH": os.environ["PATH"], "YMIR_ROOT": str(tree)}
        base.update(env)
        return Resolver(base, hostname=hostname, system=system)

    return build


def fleet(path: Path, **data) -> Path:
    return write(path, json.dumps(data))


@pytest.fixture
def origin_and_clone(tmp_path: Path):
    """A bare origin with one commit on main, and a clone of it. `advance()` moves origin on."""

    def build(name: str) -> tuple[Path, "callable"]:
        origin = tmp_path / f"{name}-origin.git"
        origin.mkdir()
        git(origin, "init", "-q", "--bare", "-b", "main")
        seed = tmp_path / f"{name}-seed"
        git(tmp_path, "clone", "-q", str(origin), str(seed))
        git(seed, "commit", "-q", "--allow-empty", "-m", "one")
        git(seed, "push", "-q", "origin", "HEAD:main")
        clone = tmp_path / name
        git(tmp_path, "clone", "-q", str(origin), str(clone))

        def advance(n: int = 1) -> None:
            for i in range(n):
                git(seed, "commit", "-q", "--allow-empty", "-m", f"more {i}")
            git(seed, "push", "-q", "origin", "HEAD:main")

        return clone, advance

    return build


@pytest.fixture
def http_server():
    """Serve one canned handler on a free loopback port. Returns the base URL."""
    servers = []

    def start(respond):
        class Handler(BaseHTTPRequestHandler):
            def _serve(self):
                length = int(self.headers.get("content-length") or 0)
                body = self.rfile.read(length)
                status, ctype, payload = respond(self.command, self.path, body)
                self.send_response(status)
                self.send_header("content-type", ctype)
                self.send_header("content-length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

            do_GET = do_POST = _serve

            def log_message(self, *args):
                pass

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        servers.append(server)
        return f"http://127.0.0.1:{server.server_address[1]}"

    yield start
    for server in servers:
        server.shutdown()
        server.server_close()
