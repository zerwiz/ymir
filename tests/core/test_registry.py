"""`ymir registry` (plan 312): one generated index from the records, on made-up seats."""
from __future__ import annotations

import base64
import json
import subprocess
import sys
import threading
import urllib.error
import urllib.request
from pathlib import Path

import pytest

from ymir import cli, registry, registry_api

from conftest import fleet, git, write

ROOT = Path(__file__).resolve().parents[2]

PROJECTS = """
projects:
- id: tool
  name: The Tool
  company: acme
  delivery: operator-merges
  git: {owner: acme, repo: tool}
  clones: {alpha: /src/tool, beta: /src/gone}
  records: {in_home: {plans: plans/}}
"""
SERVICES = """
host: alpha
services:
- {id: board, host: alpha, ports: [8485], unit: [board.service], public_url: "https://board.example.test", criticality: always}
- {id: draw, host: alpha, ports: [7311], public_url: "https://draw.example.test", criticality: wanted}
- {id: far, host: gamma, ports: [9000], criticality: wanted}
tunnels:
- {tunnel: main, config: "~/.cloudflared/config-main.yml", hostnames: [board.example.test]}
- {tunnel: dead, config: "~/.cloudflared/config-dead.yml", hostnames: [dead.example.test]}
"""
DESK = """
services:
- {name: drawing, url: "https://draw.example.test"}
"""
TEAMS = """
teams:
- {id: core, name: Core, orchestrator: {figure: lead, seat: beta}, seats: [alpha, beta], members: [{figure: smith}]}
"""


def errand(ident: str, **fields) -> dict:
    base = {key: "" for key in ("harness", "model", "window", "worktree", "project", "sender", "launch_iso",
                                "seat_state", "status")}
    return {**base, "id": ident, "done_mark": False, **fields}


def facts(**over) -> dict:
    base = {"errands": [], "agents": [], "listening": [], "tunnels": [], "switched_off": [], "clones": [],
            "capability": [], "pin": ""}
    return {**base, **over}


SEATS = {
    "alpha": facts(
        errands=[errand("live", window="w1:p1", worktree="/wt/live", harness="pi"),
                 errand("reused", window="w1:p2", worktree="/wt/old"),
                 errand("finished", done_mark=True)],
        agents=[{"pane": "w1:p1", "agent": "pi", "status": "working", "cwd": "/wt/live", "name": "", "title": "t"},
                {"pane": "w1:p2", "agent": "claude", "status": "idle", "cwd": "/wt/new", "name": "", "title": "n"}],
        listening=[8485, 8317], tunnels=["config-main.yml"], switched_off=["drawing"],
        clones=[{"path": "/src/tool", "origin": "git@host:acme/tool.git", "branch": "main", "worktrees": 2},
                {"path": "/src/stray", "origin": "https://host/acme/stray", "branch": "main", "worktrees": 0}],
        capability=[{"host": "alpha", "at": 10, "gpus": [{"name": "card", "vram_mib": 8000}],
                     "harnesses": ["pi"], "models": ["a/b"], "disk_free_gib": 5}],
    ),
    "beta": facts(agents=None, errands=[errand("blind")]),
    "gamma": {"error": "ssh: connect timed out", "asked": True},
}


@pytest.fixture
def home(tmp_path):
    base = tmp_path / "home"
    write(base / "hodd/identity/projects.yaml", PROJECTS)
    write(base / "plans/7-sharpen.md", "# 7 — sharpen the tool\n\nStatus: building\n")
    write(base / "hodd/identity/services.yaml", SERVICES)
    write(base / "config/gimle/services.yaml", DESK)
    write(base / "hodd/data/teams.yaml", TEAMS)
    fleet(base / "hodd/data/fleet.json", heart="alpha", hosts={
        "alpha": {"roles": ["heart"]}, "beta": {"roles": ["dev"]}, "gamma": {"roles": ["dev"]}})
    return base


@pytest.fixture
def index(seat, home):
    r = seat(YMIR_HOME=str(home), YMIR_ROOT=str(ROOT))
    return registry.build(r, SEATS)


def one(index, kind, ident) -> dict:
    (found,) = [x for x in index["rows"] if x["kind"] == kind and x["id"] == ident]
    return found


def test_every_kind_answers_where_who_and_up(index):
    assert {x["kind"] for x in index["rows"]} == set(registry.KINDS)
    assert index["problems"] == []
    plan = one(index, "plan", "tool/7-sharpen")
    assert plan["up"] == "building" and plan["where"] == "plans/7-sharpen.md"
    for x in index["rows"]:
        assert set(registry.COLUMNS) <= set(x)


def test_a_machine_is_up_down_or_unknown_by_what_answered(index):
    assert one(index, "machine", "alpha")["up"] == "up"
    assert "card 8000MiB" in one(index, "machine", "alpha")["detail"]
    assert one(index, "machine", "gamma")["up"] == "down"


def test_errands_are_matched_to_their_own_pane_only(index):
    assert one(index, "errand", "live")["where"] == "alpha:w1:p1"
    assert one(index, "errand", "live")["up"] == "up"
    assert one(index, "errand", "reused")["up"] == "gone", "a reused pane id is not the errand's pane"
    assert one(index, "errand", "finished")["up"] == "done"
    assert one(index, "errand", "blind")["up"] == "unknown", "herdr could not be asked"
    assert one(index, "agent", "alpha:w1:p2")["who"] == "claude"


def test_repos_are_checked_against_the_clones_and_strays_are_named(index):
    tool = one(index, "repo", "tool")
    assert tool["up"] == "missing" and "declared but not there: beta:/src/gone" in tool["detail"]
    assert "alpha:/src/tool" in tool["where"]
    assert one(index, "repo", "unregistered:alpha:stray")["registered"] is False


def test_a_switched_off_door_is_off_and_an_unasked_one_unknown(index):
    assert one(index, "door", "service:board")["up"] == "up"
    assert "raised by board.service" in one(index, "door", "service:board")["detail"]
    assert one(index, "door", "service:draw")["up"] == "off"
    assert one(index, "door", "service:far")["up"] == "unknown"
    assert one(index, "door", "tunnel:main")["up"] == "up"
    assert one(index, "door", "tunnel:dead")["up"] == "down"
    assert one(index, "door", "record:well")["up"] == "up"


def test_a_team_is_as_up_as_the_seat_that_leads_it(index):
    team = one(index, "team", "core")
    assert team["who"] == "lead on beta" and team["up"] == "up" and team["members"] == ["smith"]


def test_features_carry_catalogue_entry_ids(tmp_path):
    entries = tmp_path / "docs/features/_catalogue/entries"
    write(entries / "02-124-canary.md", "---\nsection: s\n---\n| A | **Canary** (`x`) | d | [p](docs/features/c.md) |\n")
    write(entries / "00-000-one.md", "---\nsection: s\n---\n| A | One | d | |\n")
    write(entries / "00-000-two.md", "---\nsection: s\n---\n| A | Two | d | |\n")
    write(entries / "00-002-head.md", "---\nsection: s\n---\n| Area | Feature | what | how-to |\n")
    found = {x["id"]: x for x in registry.features(tmp_path)}
    assert set(found) == {"02-124", "00-000-one", "00-000-two"}
    assert found["02-124"]["name"] == "Canary" and found["02-124"]["where"] == "docs/features/c.md"


def test_select_prefers_an_exact_id_and_needs_every_word(index):
    assert [x["id"] for x in registry.select(index, words="board")] == ["service:board"]
    assert registry.select(index, "door", "dead example")[0]["id"] == "tunnel:dead"
    assert registry.select(index, "door", "dead nothing") == []
    assert registry.kind_of("errands") == "errand" and registry.kind_of("board") == ""


def test_the_seat_collector_runs_fed_on_stdin(tmp_path):
    home = tmp_path / "home"
    write(home / "state/job.meta", "id=job\nharness=pi\nwindow=w1:p1\nsecret_thing=no\n")
    write(home / "state/job.status", "working: x\ndone: y\n")
    repo = tmp_path / "repo"
    repo.mkdir()
    git(repo, "init", "-q")
    git(repo, "remote", "add", "origin", "https://user:token@host/acme/repo.git")
    arg = base64.b64encode(json.dumps({"repo_paths": [str(repo)]}).encode()).decode()
    done = subprocess.run(
        [sys.executable, "-I", "-", arg], input=(ROOT / "ymir/seat_facts.py").read_text(),
        capture_output=True, text=True, check=True,
        env={"HOME": str(tmp_path), "PATH": "/usr/bin:/bin", "YMIR_HOME": str(home)},
    )
    got = json.loads(done.stdout)
    assert got["errands"][0]["id"] == "job" and got["errands"][0]["status"] == "done: y"
    assert "secret_thing" not in got["errands"][0]
    assert got["clones"][0]["origin"] == "https://host/acme/repo.git"
    assert "token" not in done.stdout


def test_the_api_serves_the_index_and_refuses_a_browser(seat, home, index):
    r = seat(YMIR_HOME=str(home), hostname="alpha")
    door = registry_api.server(r, 0)
    threading.Thread(target=door.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{door.server_address[1]}"

    def get(path, **headers):
        try:
            with urllib.request.urlopen(urllib.request.Request(base + path, headers=headers), timeout=5) as answer:
                return answer.status, json.load(answer)
        except urllib.error.HTTPError as error:
            return error.code, json.load(error)

    try:
        assert get("/registry")[0] == 503, "nothing written yet"
        write(registry.index_path(r), json.dumps(index))
        status, body = get("/registry?kind=team")
        assert status == 200 and [x["id"] for x in body["rows"]] == ["core"]
        assert get("/health")[1]["ok"] is True
        assert get("/registry?kind=nope")[0] == 400
        assert get("/etc")[0] == 404
        assert get("/registry", Origin="https://evil.example")[0] == 403
        assert get("/registry", Host="evil.example")[0] == 403
        post = urllib.request.Request(base + "/registry", data=b"{}")
        with pytest.raises(urllib.error.HTTPError) as refused:
            urllib.request.urlopen(post, timeout=5)
        assert refused.value.code == 501, "read-only: no verb but GET"
    finally:
        door.shutdown()
        door.server_close()


def test_the_verb_prints_a_table_and_json(monkeypatch, capsys, home, index, tmp_path):
    for key in ("YMIR_REGISTRY_URL", "BROKK_STATE_OVERRIDE"):
        monkeypatch.delenv(key, raising=False)
    monkeypatch.setenv("YMIR_HOME", str(home))
    monkeypatch.setenv("YMIR_STATE_DIR", str(tmp_path / "state"))
    monkeypatch.setenv("YMIR_HOST", "alpha")
    write(tmp_path / "state/registry/index.json", json.dumps(index))

    assert cli.main(["registry", "door"]) == 0
    out = capsys.readouterr().out
    assert "service:draw" in out and "off" in out

    assert cli.main(["registry", "--json", "team", "core"]) == 0
    assert json.loads(capsys.readouterr().out)["rows"][0]["who"] == "lead on beta"

    assert cli.main(["registry", "no-such-thing"]) == 1


def test_another_seat_asks_the_heart_and_says_so_when_it_cannot(seat, home, index, tmp_path, http_server):
    url = http_server(lambda *a: (200, "application/json", json.dumps(index).encode()))
    got, note = registry.load(seat(YMIR_HOME=str(home), hostname="beta", YMIR_REGISTRY_URL=url))
    assert note == "" and got["rows"]
    dark = seat(YMIR_HOME=str(home), hostname="beta", YMIR_REGISTRY_URL="http://127.0.0.1:1",
                YMIR_STATE_DIR=str(tmp_path / "s"))
    with pytest.raises(Exception, match="ymir registry write"):
        registry.load(dark)
    write(tmp_path / "s/registry/index.json", json.dumps(index))
    assert "did not answer" in registry.load(dark)[1]
