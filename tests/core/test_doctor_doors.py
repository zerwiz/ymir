"""The record doors answer an MCP initialize, and the a2a directory answers with its list."""
from __future__ import annotations

import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest

from conftest import fleet, write
from ymir import doctor

HELLO = {"jsonrpc": "2.0", "id": 1, "result": {"protocolVersion": "2025-03-26", "serverInfo": {"name": "stub"}}}


def wire(user_home, url):
    servers = {name: {"url": url} for name in ("well", "bolthorn", "skuld", "snotra")}
    write(user_home / ".pi" / "agent" / "mcp-adapter.json", json.dumps({"mcpServers": servers}))


def test_a_door_that_answers_initialize_in_json_is_ok(seat, user_home, http_server):
    seen = []

    def respond(method, path, body):
        seen.append((method, json.loads(body)["method"]))
        return 200, "application/json", json.dumps(HELLO).encode()

    wire(user_home, http_server(respond) + "/mcp")
    results = doctor.check_record_doors(seat())
    assert [r.status for r in results] == ["OK"] * 4, results
    assert seen[0] == ("POST", "initialize")


def test_a_door_that_answers_as_an_event_stream_is_ok(seat, user_home, http_server):
    payload = f"event: message\ndata: {json.dumps(HELLO)}\n\n".encode()
    wire(user_home, http_server(lambda *a: (200, "text/event-stream", payload)) + "/mcp")
    assert {r.status for r in doctor.check_record_doors(seat())} == {"OK"}


def test_a_web_page_on_the_port_is_not_a_door(seat, user_home, http_server):
    wire(user_home, http_server(lambda *a: (200, "text/html", b"<html>hi</html>")) + "/mcp")
    assert {r.status for r in doctor.check_record_doors(seat())} == {"FAIL"}


def test_a_json_rpc_error_is_a_fail(seat, user_home, http_server):
    error = json.dumps({"jsonrpc": "2.0", "id": 1, "error": {"code": -1, "message": "boom"}}).encode()
    wire(user_home, http_server(lambda *a: (200, "application/json", error)) + "/mcp")
    results = doctor.check_record_doors(seat())
    assert {r.status for r in results} == {"FAIL"}
    assert "boom" in results[0].detail


def test_a_wired_door_that_is_down_is_a_fail(seat, user_home):
    wire(user_home, "http://127.0.0.1:1/mcp")
    assert {r.status for r in doctor.check_record_doors(seat())} == {"FAIL"}


def test_an_undeclared_door_that_is_down_is_a_skip(seat):
    env = {name: "1" for name in ("YMIR_MCP_WELL_PORT", "YMIR_MCP_SKILLS_PORT",
                                  "YMIR_MCP_TICKETS_PORT", "YMIR_MCP_SNOTRA_PORT")}
    assert {r.status for r in doctor.check_record_doors(seat(**env))} == {"SKIP"}


def test_the_a2a_directory_that_lists_agents_is_ok(seat, http_server):
    url = http_server(lambda m, path, b: (200, "application/json", b"[]") if path == "/agents"
                      else (404, "text/plain", b"no"))
    [row] = doctor.check_a2a(seat(A2A_DIRECTORY=url))
    assert row.status == "OK", row.detail
    assert "0 agent" in row.detail


def test_an_a2a_port_that_answers_something_else_is_a_fail(seat, http_server):
    url = http_server(lambda *a: (404, "text/plain", b"no"))
    [row] = doctor.check_a2a(seat(A2A_DIRECTORY=url))
    assert row.status == "FAIL"


def test_a_declared_a2a_directory_that_is_down_is_a_fail(seat):
    [row] = doctor.check_a2a(seat(A2A_DIRECTORY="http://127.0.0.1:1"))
    assert row.status == "FAIL"


def test_a_fleet_of_one_with_no_a2a_directory_is_a_skip(tmp_path, seat):
    [row] = doctor.check_a2a(seat(YMIR_A2A_DIRECTORY_PORT="1"))
    assert row.status == "SKIP"


# ── the heart's doors ask a seat for its token (plan 194) ────────────────────
TOKEN = "t" * 43


def warded(body: bytes):
    """A door that answers only a request that carries the seat's bearer token."""
    class Handler(BaseHTTPRequestHandler):
        def _serve(self):
            self.rfile.read(int(self.headers.get("content-length") or 0))
            ok = self.headers.get("authorization") == f"Bearer {TOKEN}"
            self.send_response(200 if ok else 401)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(body) if ok else 0))
            self.end_headers()
            if ok:
                self.wfile.write(body)

        do_GET = do_POST = _serve

        def log_message(self, *args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


@pytest.fixture
def heart_seat(tmp_path, seat):
    """A seat whose heart is `localhost`, with a token door in its tree."""
    servers = []

    def build(body: bytes, *, token_script=f"echo {TOKEN}", heart_address="localhost"):
        server = warded(body)
        servers.append(server)
        registry = fleet(tmp_path / "fleet.json", heart="beta",
                         hosts={"beta": {"tailnet": heart_address}, "alpha": {}})
        write(tmp_path / "tree" / "bin" / "ward" / "door-token.sh", f"#!/bin/sh\n{token_script}\n")
        url = f"http://localhost:{server.server_address[1]}"
        return seat(YMIR_FLEET_REGISTRY=str(registry), A2A_DIRECTORY=url,
                    **{f"YMIR_RECORD_{n}_URL": url + "/mcp" for n in ("WELL", "BOLTHORN", "SKULD", "SNOTRA")})

    yield build
    for server in servers:
        server.shutdown()
        server.server_close()


def test_the_hearts_record_doors_are_asked_with_the_seats_token(heart_seat):
    results = doctor.check_record_doors(heart_seat(json.dumps(HELLO).encode()))
    assert [r.status for r in results] == ["OK"] * 4, results


def test_the_hearts_a2a_directory_is_asked_with_the_seats_token(heart_seat):
    [row] = doctor.check_a2a(heart_seat(b"[]"))
    assert row.status == "OK", row.detail


def test_a_seat_with_no_token_fails_and_says_why(heart_seat):
    r = heart_seat(b"[]", token_script="echo no token for this seat >&2; exit 1")
    [row] = doctor.check_a2a(r)
    assert row.status == "FAIL"
    assert "HTTP 401" in row.detail and "no token for this seat" in row.detail


def test_the_token_goes_to_the_heart_and_nowhere_else(heart_seat):
    [row] = doctor.check_a2a(heart_seat(b"[]", heart_address="heart.invalid"))
    assert row.status == "FAIL" and "HTTP 401" in row.detail
    assert TOKEN not in row.detail
