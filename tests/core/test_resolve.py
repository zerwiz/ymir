"""The one resolver: env first, then the recorded choice, then one documented default (Rule 07)."""
from __future__ import annotations

from pathlib import Path

import pytest

from conftest import fleet, make_tree, write
from ymir import resolve
from ymir.errors import YmirError


# ── the repository root ──────────────────────────────────────────────────────
def test_root_is_found_by_walking_up_to_the_markers_at_any_depth(tmp_path):
    tree = make_tree(tmp_path / "t")
    deep = tree / "a" / "b" / "c" / "d"
    deep.mkdir(parents=True)
    assert resolve.find_root(deep) == tree


def test_root_walk_refuses_when_no_marker_exists(tmp_path):
    with pytest.raises(YmirError, match="RULES"):
        resolve.find_root(tmp_path)


def test_root_env_override_wins(tmp_path, seat):
    other = make_tree(tmp_path / "other")
    assert seat(YMIR_ROOT=str(other)).root() == other


def test_root_of_the_installed_code_is_this_repository():
    root = resolve.Resolver({}).root()
    assert (root / "ymir" / "resolve.py").is_file()


# ── the home and its shelves (ported from bin/vault/hoard-lib.sh) ────────────
def test_home_env_wins_over_record_and_default(tmp_path, seat, user_home):
    write(user_home / ".config" / "ymir" / "home", "/recorded\n")
    assert seat(YMIR_HOME="/from-env").home() == Path("/from-env")


def test_home_record_keeps_inner_spaces_and_trims_edges_and_cr(seat, user_home):
    write(user_home / ".config" / "ymir" / "home", "  /mnt/c/Users/Some One/ymirhome \r\n")
    assert seat().home() == Path("/mnt/c/Users/Some One/ymirhome")


def test_home_default_differs_on_macos(seat, user_home):
    assert seat().home() == user_home / "Documents" / "ymirhome"
    assert seat(system="Darwin").home() == user_home / "ymirhome"


def test_shelves_hang_off_the_home(seat):
    r = seat(YMIR_HOME="/h")
    assert r.hoard() == Path("/h/hodd")
    assert r.data_dir() == Path("/h/hodd/data")
    assert r.state_dir() == Path("/h/state")
    assert r.settings_dir() == Path("/h/config")
    assert r.life_dir() == Path("/h/life")
    assert r.local_env() == Path("/h/.env.local")
    assert r.memory_store() == Path("/h/hodd/memory/kaia.engram")


def test_every_shelf_has_an_env_override(seat):
    r = seat(YMIR_HOME="/h", YMIR_HOARD="/a", YMIR_DATA_DIR="/b", YMIR_STATE_DIR="/c",
             YMIR_SETTINGS_DIR="/d", YMIR_LIFE_DIR="/e", YMIR_ENV_FILE="/f")
    assert [str(p) for p in (r.hoard(), r.data_dir(), r.state_dir(), r.settings_dir(), r.life_dir(),
                             r.local_env())] == ["/a", "/b", "/c", "/d", "/e", "/f"]


def test_brokk_state_override_beats_ymir_state_dir(seat):
    assert seat(BROKK_STATE_OVERRIDE="/x", YMIR_STATE_DIR="/y").state_dir() == Path("/x")


# ── the runtime pin ──────────────────────────────────────────────────────────
def test_pin_comes_from_runtime_env_with_home_expanded(tmp_path, seat, user_home):
    home = tmp_path / "h"
    write(home / "config" / "runtime.env",
          '# comment\nexport YMIR_RUNTIME_DIR="$HOME/pinned"\nYMIR_RUNTIME_BRANCH="release"\n')
    r = seat(YMIR_HOME=str(home))
    assert r.runtime_pin() == user_home / "pinned"
    assert r.runtime_branch() == "release"


def test_pin_env_wins(seat):
    assert seat(YMIR_RUNTIME_DIR="/pin").runtime_pin() == Path("/pin")


def test_pin_default_only_when_a_checkout_is_seated_there(seat, user_home):
    assert seat().runtime_pin() is None
    (user_home / "ymir-runtime" / ".git").mkdir(parents=True)
    assert seat().runtime_pin() == user_home / "ymir-runtime"
    assert seat().runtime_branch() == "main"


def test_doors_tree_is_the_pin_when_it_has_bin_else_the_running_tree(tmp_path, seat):
    assert seat().doors_tree() == tmp_path / "tree"
    pin = make_tree(tmp_path / "pin")
    assert seat(YMIR_RUNTIME_DIR=str(pin)).doors_tree() == pin


# ── the source checkout ──────────────────────────────────────────────────────
def test_checkout_env_wins(seat):
    assert seat(YMIR_REPO="/src/ymir").checkout() == Path("/src/ymir")


def test_checkout_default_is_the_users_clone_not_the_pin(seat, user_home):
    (user_home / "ymir" / ".git").mkdir(parents=True)
    assert seat().checkout() == user_home / "ymir"


def test_checkout_is_none_when_the_only_tree_is_the_pin(tmp_path, seat):
    pin = make_tree(tmp_path / "pin")
    (pin / ".git").mkdir()
    assert seat(YMIR_ROOT=str(pin), YMIR_RUNTIME_DIR=str(pin)).checkout() is None


# ── the fleet registry ───────────────────────────────────────────────────────
@pytest.fixture
def registry(tmp_path):
    return fleet(tmp_path / "h" / "hodd" / "data" / "fleet.json", heart="beta", hosts={
        "alpha": {"roles": ["forge", "dev"], "user": "ann", "tailnet": "alpha.example"},
        "beta": {"roles": ["heart"], "user": "bob", "tailnet": "beta.example"},
    })


def test_fleet_reads_this_hosts_roles_the_heart_tailnet_and_users(tmp_path, seat, registry):
    f = seat(YMIR_HOME=str(tmp_path / "h")).fleet()
    assert f.hostname == "alpha"
    assert f.roles == ("forge", "dev")
    assert f.heart == "beta"
    assert f.is_heart is False
    assert f.tailnet("beta") == "beta.example"
    assert f.user("beta") == "bob"
    assert f.ssh_target("beta") == "bob@beta.example"


def test_fleet_env_overrides_host_role_and_heart(tmp_path, seat, registry):
    f = seat(YMIR_HOME=str(tmp_path / "h"), YMIR_HOST="beta", YMIR_ROLE="dev", YMIR_HEART="alpha").fleet()
    assert (f.hostname, f.roles, f.heart) == ("beta", ("dev",), "alpha")


def test_a_home_with_no_registry_is_a_fleet_of_one_that_invents_nothing(tmp_path, seat):
    f = seat(YMIR_HOME=str(tmp_path / "none")).fleet()
    assert (f.present, f.roles, f.heart, f.tailnet("alpha"), f.ssh_target("alpha")) == (False, (), "", "", "")


def test_a_broken_registry_is_a_named_refusal_not_an_empty_fleet(tmp_path, seat):
    path = write(tmp_path / "h" / "hodd" / "data" / "fleet.json", "{not json")
    with pytest.raises(YmirError, match=str(path)):
        seat(YMIR_HOME=str(tmp_path / "h")).fleet()


# ── ports and the doors' addresses ───────────────────────────────────────────
def test_every_port_has_a_default_and_reads_its_env(seat):
    assert seat().port("mcp_well") == 8317
    assert seat(YMIR_MCP_WELL_PORT="18317").port("mcp_well") == 18317
    for name, spec in resolve.PORTS.items():
        assert seat().port(name) == spec.default
        assert seat(**{spec.env[0]: "12345"}).port(name) == 12345


def test_a_port_that_is_not_a_number_is_refused_naming_the_variable(seat):
    with pytest.raises(YmirError, match="YMIR_MCP_WELL_PORT"):
        seat(YMIR_MCP_WELL_PORT="abc").port("mcp_well")


def test_an_unknown_port_name_is_refused(seat):
    with pytest.raises(YmirError, match="nope"):
        seat().port("nope")


def test_record_doors_follow_the_seats_own_wiring(seat, user_home):
    write(user_home / ".pi" / "agent" / "mcp-adapter.json",
          '{"mcpServers":{"well":{"url":"http://wired.example:1/mcp"}}}')
    door = {d.name: d for d in seat().record_doors()}["well"]
    assert (door.url, door.declared_by) == ("http://wired.example:1/mcp", "mcp-adapter.json")


def test_record_doors_default_to_the_hearts_tailnet(tmp_path, seat, registry):
    doors = {d.name: d for d in seat(YMIR_HOME=str(tmp_path / "h")).record_doors()}
    assert sorted(doors) == ["bolthorn", "skuld", "snotra", "well"]
    assert doors["skuld"].url == "http://beta.example:8320/mcp"
    assert doors["skuld"].declared_by == "fleet.json"


def test_the_heart_reaches_its_own_doors_on_loopback(tmp_path, seat, registry):
    doors = {d.name: d for d in seat(YMIR_HOME=str(tmp_path / "h"), hostname="beta").record_doors()}
    assert doors["well"].url == "http://127.0.0.1:8317/mcp"


def test_with_nothing_declared_a_door_is_marked_default(seat):
    assert {d.declared_by for d in seat().record_doors()} == {""}


def test_a2a_directory_env_then_heart_then_loopback(tmp_path, seat, registry):
    assert seat(A2A_DIRECTORY="http://d.example:9").a2a_directory().url == "http://d.example:9"
    assert seat(YMIR_HOME=str(tmp_path / "h")).a2a_directory().url == "http://beta.example:7777"
    lone = seat(YMIR_HOME=str(tmp_path / "none")).a2a_directory()
    assert (lone.url, lone.declared_by) == ("http://127.0.0.1:7777", "")
