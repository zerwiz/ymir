#!/usr/bin/env python3
"""web.py — the business hall's web face, behind the sign-in the house's team suite already uses.

No login of its own. A loopback proxy asks that suite's sign-in bridge about every request (`forward_auth`,
with the app's name fixed in the file), lets only the operator's address through, and passes the rest to the
hall on loopback. `/letters` is the page where the operator answers a waiting letter. A tunnel, if any, dials
this proxy's port, never the hall's.
"""
from __future__ import annotations

import html
import os
import re
import secrets
import shutil
import signal
import socket
import subprocess
import threading
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import desk
import letters


def on_this_machine(host: str) -> bool:
    """True when every address the name gives can be bound here, so nothing sent to it leaves the machine."""
    try:
        found = {row[4][0] for row in socket.getaddrinfo(host, None, socket.AF_INET, socket.SOCK_STREAM)}
        for address in found:
            if address == "0.0.0.0":
                return False
            with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
                probe.bind((address, 0))
    except OSError:
        return False
    return bool(found)


def settings(cfg: dict) -> dict:
    web = cfg.get("web") or {}
    if not web:
        raise desk.Unconfigured("no `web:` in config/business.yaml — the hall has no web face")
    host = str(web.get("host") or "").strip().lower()
    bridge = str(web.get("bridge") or "").strip()
    rules = str(web.get("rules") or "").strip()
    if not re.fullmatch(r"[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+", host):
        raise desk.Refused("web.host must be the app's own host name")
    if not re.fullmatch(r"[A-Za-z0-9.\-]+:\d{1,5}", bridge):
        raise desk.Refused("web.bridge must be the sign-in bridge as host:port")
    if not on_this_machine(bridge.rsplit(":", 1)[0]):
        raise desk.Refused("web.bridge must be an address of this machine: the question to it is not encrypted")
    if not rules:
        raise desk.Refused("web.rules must name the sign-in bridge's per-app rules file")
    operator = desk.read_yaml(desk.ymir_home() / "hodd" / "identity" / "operator.yaml")
    mail = str(web.get("email") or operator.get("email") or "").strip().lower()
    if not re.fullmatch(r"[^@\s{}\"]+@[^@\s{}\"]+", mail):
        raise desk.Unconfigured("no operator address: set `email:` in hodd/identity/operator.yaml or web.email")
    path = str(web.get("auth_path") or "/api/authz")
    if not re.fullmatch(r"/[A-Za-z0-9/_-]+", path):
        raise desk.Refused("web.auth_path must be a plain path")
    return {"host": host, "bridge": bridge, "email": mail, "auth_path": path,
            "rules": os.path.expanduser(rules), "port": int(web.get("port") or 8498),
            "page_port": int(web.get("page_port") or 8499), "image": str(web.get("image") or "caddy:2")}


def check_rules(web: dict) -> None:
    """The bridge lets any hall member into a host it has no line for. So the line must be there, and name one."""
    try:
        with open(web["rules"], encoding="utf-8") as fh:
            text = fh.read()
    except OSError:
        raise desk.Refused(f"the sign-in rules file cannot be read ({web['rules']}) — the web face stays down")
    lines = [l.split("#", 1)[0].strip() for l in text.splitlines()]
    rows = [[a.strip().lower() for a in l.split(":", 1)[1].split(",") if a.strip()]
            for l in lines if ":" in l and l.split(":", 1)[0].strip().lower() == web["host"]]
    if rows != [[web["email"]]]:
        raise desk.Refused(f"{web['rules']} must hold exactly one line `{web['host']}: <the operator's address>`")


def caddyfile(web: dict, hall_port: int, key: str) -> str:
    host = web["host"]
    return f"""# Rendered by bin/business/desk.sh web on every start; edit config/business.yaml.
{{
	admin off
	auto_https off
}}
:{web['port']} {{
	bind 127.0.0.1
	route {{
		# a caller never names itself
		request_header -Remote-User
		request_header -Remote-Groups
		request_header -Remote-Name
		request_header -Remote-Email
		request_header -X-Desk-Key
		# the house sign-in decides; the app's name is fixed here so no request can name another app
		forward_auth {web['bridge']} {{
			uri {web['auth_path']}?app={host}
			copy_headers Remote-User Remote-Groups Remote-Name Remote-Email
			header_up X-Forwarded-Method {{method}}
			header_up X-Forwarded-Proto https
			header_up X-Forwarded-Host {host}
			header_up X-Forwarded-Uri {{uri}}
			header_up X-Original-URL https://{host}{{uri}}
		}}
		# and the operator alone, whatever the rules file says tomorrow
		@stranger not header Remote-Email {web['email']}
		respond @stranger "This hall answers its operator only." 403
		# the engines' own door stays on this machine
		respond /mcp* 403
		@letters path /letters /letters/*
		reverse_proxy @letters 127.0.0.1:{web['page_port']} {{
			header_up X-Desk-Key {key}
		}}
		reverse_proxy 127.0.0.1:{hall_port} {{
			header_up X-Forwarded-Proto https
			header_up X-Forwarded-Host {host}
			flush_interval -1
		}}
	}}
}}
"""


# ── the letters page ─────────────────────────────────────────────────────────
def page(cfg: dict, note: str = "") -> str:
    yes, no = letters.labels(cfg)
    rows = []
    for r in letters.records(cfg):
        if r.get("status") != "offered":
            continue
        rows.append(f"""<section><pre>{html.escape(r['text'])}</pre>
<form method="post" action="/letters/decide"><input type="hidden" name="ref" value="{html.escape(r['ref'])}">
<button name="answer" value="y">{html.escape(yes)}</button> <button name="answer" value="n">{html.escape(no)}</button></form></section>""")
    body = "".join(rows) or "<p>No letter waits for your word.</p>"
    said = f"<p><strong>{html.escape(note)}</strong></p>" if note else ""
    return ("<!doctype html><html lang=\"en\"><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,"
            "initial-scale=1\"><title>Letters</title><style>body{font:16px system-ui;margin:16px auto;max-width:42rem;"
            "padding:0 16px}pre{white-space:pre-wrap;overflow-wrap:anywhere}button{font-size:1rem;padding:.7rem 1.2rem}"
            "section{border-top:1px solid #888;padding:12px 0}</style>"
            f"<h1>Letters</h1>{said}{body}<p><a href=\"/\">Back to the hall</a></p></html>")


def handler(cfg: dict, web: dict, key: str):
    class Page(BaseHTTPRequestHandler):
        def allowed(self) -> bool:
            """Only the proxy, speaking for the operator: another process on this machine holds no key."""
            return (secrets.compare_digest(self.headers.get("X-Desk-Key", ""), key)
                    and self.headers.get("Remote-Email", "").lower() == web["email"])

        def answer(self, code: int, text: str) -> None:
            data = text.encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; "
                             "form-action 'self'; frame-ancestors 'none'")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            if not self.allowed():
                return self.answer(403, "refused")
            if self.path.rstrip("/") != "/letters":
                return self.answer(404, "not here")
            self.answer(200, page(cfg))

        def do_POST(self):
            if not self.allowed() or self.headers.get("Origin", "") != f"https://{web['host']}":
                return self.answer(403, "refused")
            length = min(int(self.headers.get("Content-Length") or 0), 4096)
            form = urllib.parse.parse_qs(self.rfile.read(length).decode("utf-8", "replace"))
            ref, said = form.get("ref", [""])[0], form.get("answer", [""])[0]
            if self.path != "/letters/decide" or said not in ("y", "n"):
                return self.answer(400, "not understood")
            try:
                note = letters.decide(cfg, ref, said == "y")
            except (desk.Refused, desk.Unconfigured, OSError, subprocess.SubprocessError) as exc:
                note = f"Nothing is certain: {exc}. Look in Gmail before answering again."
            self.answer(200, page(cfg, note))

        def log_message(self, *_):
            pass

    return Page


def proxy_command(web: dict, file) -> list[str]:
    binary = shutil.which("caddy")
    if binary:
        return [binary, "run", "--config", str(file), "--adapter", "caddyfile"]
    docker = shutil.which("docker")
    if not docker:
        raise desk.Refused("the web face needs `caddy` or `docker` on this machine")
    # one container, removed when it stops, labelled with its owner, with no restart policy of its own
    return [docker, "run", "--rm", "--name", "business-web", "--network", "host", "--label",
            "ymir.owner=business-desk", "-v", f"{file}:/etc/caddy/Caddyfile:ro", web["image"]]


def run(cfg: dict) -> int:
    desk.need_heart()
    web = settings(cfg)
    check_rules(web)
    key = secrets.token_hex(24)
    file = desk.place(cfg) / "web" / "Caddyfile"
    desk.write_private(file, caddyfile(web, desk.hall_port(cfg), key))
    command = proxy_command(web, file)
    server = ThreadingHTTPServer(("127.0.0.1", web["page_port"]), handler(cfg, web, key))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    child = subprocess.Popen(command)
    signal.signal(signal.SIGTERM, lambda *_: child.terminate())
    desk.say("web face", f"127.0.0.1:{web['port']} for {web['host']} — a tunnel dials this port, never the hall's")
    try:
        child.wait()
    finally:
        if child.poll() is None:
            child.terminate()
            child.wait(timeout=30)
        server.shutdown()
    return 0 if child.returncode in (0, -signal.SIGTERM) else 1
