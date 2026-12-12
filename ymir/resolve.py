"""The ONE resolver: every root, the fleet registry and every port, asked here and nowhere else.

Precedence, for every value (Rule 07): **env → the recorded choice → one documented default**.

    root          the tree this code runs from      ($YMIR_ROOT → $BROKK_ROOT_OVERRIDE → walk up)
    checkout      the user's source clone           ($YMIR_REPO → runtime.env → ~/ymir → this clone)
    home          the operator's home               ($YMIR_HOME → ~/.config/ymir/home → default)
    hoard         the record inside it              ($YMIR_HOARD → <home>/hodd)
    data_dir      this machine's records            ($YMIR_DATA_DIR → <hoard>/data)
    state_dir     runtime state          ($BROKK_STATE_OVERRIDE → $YMIR_STATE_DIR → <home>/state)
    settings_dir  the operator's settings           ($YMIR_SETTINGS_DIR → <home>/config)
    life_dir      the operator's own material       ($YMIR_LIFE_DIR → <home>/life)
    runtime_pin   the pinned runtime     ($YMIR_RUNTIME_DIR → <settings>/runtime.env → ~/ymir-runtime)
    fleet         the registry           ($YMIR_FLEET_REGISTRY → <data>/fleet.json)

The home law is ported from `bin/vault/hoard-lib.sh`; the root walk replaces the repeated
"walk up to .pi and RULES" shell blocks. A root is never found by counting `..` (Rule 12).
Nothing here writes, and nothing here names a machine, a person or a realm (Rule 04).
"""
from __future__ import annotations

import json
import os
import platform
import socket
import subprocess
from dataclasses import dataclass
from functools import cached_property
from pathlib import Path
from typing import Mapping

from ymir.errors import YmirError

ROOT_MARKERS = (".pi", "RULES")
DEFAULT_HOME = "Documents/ymirhome"
# macOS keeps the home OUTSIDE ~/Documents: TCC refuses a launchd agent that opens it.
DEFAULT_HOME_DARWIN = "ymirhome"
DEFAULT_PIN = "ymir-runtime"
DEFAULT_CHECKOUT = "ymir"
DEFAULT_BRANCH = "main"
LOOPBACK = "127.0.0.1"


@dataclass(frozen=True)
class Port:
    env: tuple[str, ...]  # the variables that override it, first set wins
    default: int
    what: str


# THE port table. A service's one documented default lives here (Rule 07).
PORTS: dict[str, Port] = {
    "mcp_gateway": Port(("YMIR_MCP_GATEWAY_PORT", "MCP_GATEWAY_PORT"), 8316, "this seat's MCP gateway"),
    "mcp_well": Port(("YMIR_MCP_WELL_PORT",), 8317, "record door: the well"),
    "cards": Port(("YMIR_CARDS_PORT",), 8318, "record door: the cards"),
    "mcp_skills": Port(("YMIR_MCP_SKILLS_PORT",), 8319, "record door: skills (bolthorn)"),
    "mcp_tickets": Port(("YMIR_MCP_TICKETS_PORT",), 8320, "record door: plans and tickets (skuld)"),
    "mcp_snotra": Port(("YMIR_MCP_SNOTRA_PORT",), 8321, "record door: meetings (snotra)"),
    "snotra_ear": Port(("SNOTRA_EAR_PORT",), 8322, "the ear"),
    "home_door": Port(("YMIR_HOME_DOOR_PORT",), 8324, "the heart's home door"),  # allow-port: the one table of ports
    "registry": Port(("YMIR_REGISTRY_PORT",), 11752, "the registry, read-only (plan 312)"),  # allow-port: 8323 is the calendar mesh door's default (tools/calendar/reader.mjs); a warded door is published at port+20000, so a five-digit port below 12768 keeps its ward under the ephemeral range (RULES/07-C)
    "a2a_directory": Port(("YMIR_A2A_DIRECTORY_PORT",), 7777, "the a2a directory"),
    "a2a": Port(("A2A_PORT",), 8391, "an agent's a2a card"),
    "gna_desk": Port(("GNA_DESK_PORT",), 8494, "the mail desk"),
    "voice": Port(("YMIR_VOICE_PORT",), 8890, "the voice"),
    "rodd_proxy": Port(("RODD_PROXY_PORT",), 8893, "the voice head proxy"),
    "mimir_bridge": Port(("MIMIRSBRUNN_PORT",), 4602, "the local well bridge"),
    "opencode_bridge": Port(("OPENCODE_GO_BRIDGE_PORT",), 4603, "the model bridge"),
    "hnoss_bridge": Port(("YMIR_HNOSS_BRIDGE_PORT",), 4613, "the design bridge"),
    "hlidskjalf": Port(("HLIDSKJALF_PORT", "YMIR_HLIDSKJALF_PORT"), 3888, "Hlidskjalf, the page"),
    "hlidskjalf_api": Port(("HLIDSKJALF_API_PORT",), 3889, "Hlidskjalf, the API"),
    "sessrumnir": Port(("SESSRUMNIR_PORT",), 3890, "Sessrumnir"),
    "odrerir": Port(("ODRERIR_PORT",), 4322, "Odrerir"),
    "smidja_api": Port(("SMIDJA_VIZ_API_PORT",), 8437, "the smithy, the API"),
    "smidja_ui": Port(("SMIDJA_VIZ_UI_PORT",), 8438, "the smithy, the page"),
}

# The record doors every seat's agents read: MCP server name → port name.
RECORD_DOORS = {"well": "mcp_well", "bolthorn": "mcp_skills", "skuld": "mcp_tickets", "snotra": "mcp_snotra"}
# pi's two MCP files, in the order they are believed.
PI_MCP_FILES = ("mcp-adapter.json", "mcp.json")


@dataclass(frozen=True)
class Address:
    name: str
    url: str
    declared_by: str  # env · mcp-adapter.json · mcp.json · fleet.json · "" (nothing declares it)


@dataclass(frozen=True)
class Fleet:
    path: Path
    present: bool
    hostname: str
    roles: tuple[str, ...]
    heart: str
    hosts: Mapping[str, dict]

    @property
    def is_heart(self) -> bool:
        return bool(self.heart) and self.heart == self.hostname

    def _field(self, host: str, key: str) -> str:
        return str(self.hosts.get(host, {}).get(key) or "")

    def tailnet(self, host: str) -> str:
        return self._field(host, "tailnet")

    def user(self, host: str) -> str:
        return self._field(host, "user")

    def ssh_target(self, host: str) -> str:
        """`user@tailnet-name`, or empty when the registry does not hold both."""
        user, address = self.user(host), self.tailnet(host)
        return f"{user}@{address}" if user and address else ""


def find_root(start: Path) -> Path:
    """The nearest directory at or above `start` that carries the repository markers."""
    start = Path(start).resolve()
    for candidate in (start, *start.parents):
        if all((candidate / marker).is_dir() for marker in ROOT_MARKERS):
            return candidate
    raise YmirError(
        f"no Ymir tree at or above {start}: no directory holds both {' and '.join(ROOT_MARKERS)}. "
        "Set YMIR_ROOT to the tree."
    )


class Resolver:
    """Every answer for one environment. Build one per run and pass it around."""

    def __init__(self, env: Mapping[str, str] | None = None, *, hostname: str | None = None,
                 system: str | None = None):
        self.env: dict[str, str] = dict(os.environ if env is None else env)
        self._hostname = hostname
        self.system = system or platform.system()

    def _get(self, *keys: str) -> str:
        return next((self.env[k] for k in keys if self.env.get(k)), "")

    @property
    def user_home(self) -> Path:
        return Path(self.env.get("HOME") or Path.home())

    def _path(self, value: str) -> Path:
        if value == "~" or value.startswith("~/"):
            return self.user_home / value[2:]
        return Path(value)

    def _override(self, default: Path, *keys: str) -> Path:
        value = self._get(*keys)
        return self._path(value) if value else default

    @property
    def config_home(self) -> Path:
        """XDG_CONFIG_HOME, where this machine's own choices and user units live."""
        return self._override(self.user_home / ".config", "XDG_CONFIG_HOME")

    # ── trees ────────────────────────────────────────────────────────────────
    def root(self) -> Path:
        explicit = self._get("YMIR_ROOT", "BROKK_ROOT_OVERRIDE")
        return self._path(explicit) if explicit else find_root(Path(__file__).parent)

    def runtime_env(self) -> dict[str, str]:
        """`<settings>/runtime.env` as a mapping. `$HOME` and a leading `~` expand; nothing else."""
        try:
            text = (self.settings_dir() / "runtime.env").read_text(encoding="utf-8", errors="replace")
        except OSError:
            return {}
        values: dict[str, str] = {}
        home = str(self.user_home)
        for line in text.splitlines():
            line = line.strip().removeprefix("export ").strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, value = line.split("=", 1)
            value = value.strip().strip('"').strip("'").replace("${HOME}", home).replace("$HOME", home)
            values[key.strip()] = str(self._path(value)) if value.startswith("~/") else value
        return values

    def runtime_pin(self) -> Path | None:
        """The pinned runtime, or None when this seat has none."""
        value = self._get("YMIR_RUNTIME_DIR") or self.runtime_env().get("YMIR_RUNTIME_DIR", "")
        if value:
            return self._path(value)
        default = self.user_home / DEFAULT_PIN
        return default if (default / ".git").exists() else None

    def runtime_branch(self) -> str:
        return self._get("YMIR_RUNTIME_BRANCH") or self.runtime_env().get("YMIR_RUNTIME_BRANCH") or DEFAULT_BRANCH

    def doors_tree(self) -> Path:
        """The tree whose `bin/` doors a seat actually runs: the pin, else the running tree."""
        pin = self.runtime_pin()
        return pin if pin and (pin / "bin").is_dir() else self.root()

    def checkout(self) -> Path | None:
        """The source clone the user develops in. None on a seat that only runs a release."""
        value = self._get("YMIR_REPO") or self.runtime_env().get("YMIR_REPO", "")
        if value:
            return self._path(value)
        default = self.user_home / DEFAULT_CHECKOUT
        if (default / ".git").exists():
            return default
        # Elsewhere: the MAIN tree of the clone this code runs from (a worktree's branch is not
        # the seat's code), unless that is the pin itself.
        root = self.root()
        if not (root / ".git").exists():
            return None
        main = root
        if (root / ".git").is_file():
            done = subprocess.run(
                ["git", "-C", str(root), "rev-parse", "--path-format=absolute", "--git-common-dir"],
                capture_output=True, text=True, timeout=10, check=False,
            )
            if done.returncode == 0:
                main = Path(done.stdout.strip()).parent
        pin = self.runtime_pin()
        return None if pin and main.resolve() == pin.resolve() else main

    # ── the home and its shelves ─────────────────────────────────────────────
    def _recorded_home(self) -> str:
        """The choice recorded at installation. Edges trimmed only: a path may hold spaces."""
        config = self._override(self.config_home / "ymir", "YMIR_CONFIG_DIR")
        try:
            return (config / "home").read_text(encoding="utf-8").split("\n", 1)[0].strip()
        except OSError:
            return ""

    def home(self) -> Path:
        value = self._get("YMIR_HOME") or self._recorded_home() or self._get("YMIR_HOME_DEFAULT")
        if value:
            return self._path(value)
        return self.user_home / (DEFAULT_HOME_DARWIN if self.system == "Darwin" else DEFAULT_HOME)

    def hoard(self) -> Path:
        return self._override(self.home() / "hodd", "YMIR_HOARD")

    def data_dir(self) -> Path:
        return self._override(self.hoard() / "data", "BROKK_DATA_OVERRIDE", "YMIR_DATA_DIR")

    def state_dir(self) -> Path:
        return self._override(self.home() / "state", "BROKK_STATE_OVERRIDE", "YMIR_STATE_DIR")

    def settings_dir(self) -> Path:
        return self._override(self.home() / "config", "BROKK_CONFIG_OVERRIDE", "YMIR_SETTINGS_DIR")

    def life_dir(self) -> Path:
        return self._override(self.home() / "life", "YMIR_LIFE_DIR")

    def local_env(self) -> Path:
        return self._override(self.home() / ".env.local", "YMIR_ENV_FILE")

    def memory_store(self) -> Path:
        # the well is one memory, always in the hoard
        return self.home() / "hodd" / "memory" / "kaia.engram"

    # ── the fleet ────────────────────────────────────────────────────────────
    @property
    def hostname(self) -> str:
        return (self.env.get("YMIR_HOST") or self._hostname or socket.gethostname().split(".")[0]).lower()

    @cached_property
    def _fleet(self) -> Fleet:
        path = self._override(self.data_dir() / "fleet.json", "YMIR_FLEET_REGISTRY")
        data: dict = {}
        present = path.is_file()
        if present:
            try:
                data = json.loads(path.read_text(encoding="utf-8"))
                if not isinstance(data, dict) or not isinstance(data.get("hosts", {}), dict):
                    raise ValueError("expected an object with a `hosts` object")
            except (OSError, ValueError) as error:
                raise YmirError(f"the fleet registry {path} cannot be read ({error}). Fix the file.") from error
        hosts = {name: row for name, row in data.get("hosts", {}).items() if isinstance(row, dict)}
        declared = self.env.get("YMIR_ROLE")
        roles = declared.replace(",", " ").split() if declared else hosts.get(self.hostname, {}).get("roles", [])
        return Fleet(
            path=path,
            present=present,
            hostname=self.hostname,
            roles=tuple(roles),
            heart=self.env.get("YMIR_HEART") or str(data.get("heart") or ""),
            hosts=hosts,
        )

    def fleet(self) -> Fleet:
        return self._fleet

    # ── ports and addresses ──────────────────────────────────────────────────
    def port(self, name: str) -> int:
        spec = PORTS.get(name)
        if spec is None:
            raise YmirError(f"no port named {name!r}. Known: {', '.join(sorted(PORTS))}.")
        for key in spec.env:
            value = self.env.get(key)
            if value:
                if not value.isdigit() or not 0 < int(value) < 65536:
                    raise YmirError(f"{key}={value!r} is not a port number. Unset it or give 1-65535.")
                return int(value)
        return spec.default

    def _heart_host(self) -> tuple[str, str]:
        """(address of the record's host, who declared it). Loopback on the heart itself."""
        fleet = self.fleet()
        if fleet.is_heart:
            return LOOPBACK, "fleet.json"
        address = fleet.tailnet(fleet.heart) if fleet.heart else ""
        return (address, "fleet.json") if address else (LOOPBACK, "")

    def _pi_wiring(self) -> dict[str, tuple[str, str]]:
        """MCP server name → (url, file) as pi on this seat is wired."""
        wired: dict[str, tuple[str, str]] = {}
        for name in PI_MCP_FILES:
            try:
                data = json.loads((self.user_home / ".pi" / "agent" / name).read_text(encoding="utf-8"))
                servers = data.get("mcpServers", {}).items()
            except (OSError, ValueError, AttributeError):
                continue
            for server, row in servers:
                if isinstance(row, dict) and row.get("url"):
                    wired.setdefault(server, (str(row["url"]), name))
        return wired

    def record_doors(self) -> list[Address]:
        """Where this seat's agents reach each record door: env, else its wiring, else the heart."""
        wired = self._pi_wiring()
        host, host_by = self._heart_host()
        doors = []
        for name, port_name in RECORD_DOORS.items():
            override = self.env.get(f"YMIR_RECORD_{name.upper()}_URL")
            if override:
                doors.append(Address(name, override, "env"))
            elif name in wired:
                doors.append(Address(name, *wired[name]))
            else:
                doors.append(Address(name, f"http://{host}:{self.port(port_name)}/mcp", host_by))
        return doors

    def registry_url(self) -> str:
        """Where the generated registry is read: env, else the heart's door."""
        override = self.env.get("YMIR_REGISTRY_URL")
        if override:
            return override.rstrip("/")
        host, _ = self._heart_host()
        return f"http://{host}:{self.port('registry')}"

    def a2a_directory(self) -> Address:
        override = self._get("A2A_DIRECTORY", "A2A_DIRECTORY_URL")
        if override:
            return Address("a2a", override.rstrip("/"), "env")
        host, host_by = self._heart_host()
        return Address("a2a", f"http://{host}:{self.port('a2a_directory')}", host_by)
