"""What every scanner module asks the same way: roots, the seat's name, the fleet, secrets, redaction."""

from __future__ import annotations

import importlib.util
import json
import os
import socket
import subprocess
from functools import cache
from pathlib import Path
from typing import Mapping

from .. import paths

CODE_ROOT = Path(__file__).resolve().parents[3]


class ScanError(Exception):
    """A failure the operator can act on: the message says what to do."""


class NotSetUp(ScanError):
    """The heart has no sessions database yet: nothing is broken here, the lines wait. Exit 78 (not here)."""


NOT_SET_UP = 78  # EX_CONFIG: the Nornir clock logs it as a named skip, never a failure


def environment(env: Mapping[str, str] | None) -> dict[str, str]:
    return dict(os.environ if env is None else env)


def seat_name(env: Mapping[str, str]) -> str:
    return env.get("YMIR_SEAT") or socket.gethostname().split(".")[0].lower()


def user_home(env: Mapping[str, str]) -> Path:
    return Path(env.get("HOME") or Path.home())


def state_dir(env: Mapping[str, str]) -> Path:
    return paths.resolve(env).state / "sessions"


def fleet(env: Mapping[str, str]) -> dict:
    """The fleet registry, or {} on a machine that has none (one computer is complete alone)."""
    path = Path(env.get("YMIR_FLEET_REGISTRY") or paths.resolve(env).data / "fleet.json")
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def secret(env: Mapping[str, str], name: str) -> str:
    """The env's value, else the hoard's (`hodd.sh get`). A secret is never written anywhere."""
    if env.get(name):
        return env[name]
    door = CODE_ROOT / "bin" / "vault" / "hodd.sh"
    try:
        done = subprocess.run(["bash", str(door), "get", "secrets/platform.env", name], env=dict(env),
                              capture_output=True, text=True, timeout=30, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return done.stdout.strip() if done.returncode == 0 else ""


@cache
def _house():
    """`sessions_index.py` owns the house's secret patterns; one set of patterns, not two."""
    path = CODE_ROOT / "bin" / "records" / "sessions_index.py"
    spec = importlib.util.spec_from_file_location("sessions_index", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def vault_mount(env: Mapping[str, str]) -> str:
    return os.path.realpath(env.get("YMIR_VAULT_MNT") or str(user_home(env) / "Vault"))


def in_vault(cwd: str, env: Mapping[str, str]) -> bool:
    if not cwd:
        return False
    here, vault = os.path.realpath(cwd), vault_mount(env)
    return here == vault or here.startswith(vault + os.sep)


def redact(text: str, env: Mapping[str, str], limit: int = 240) -> str:
    """One line, the end of the output, with secrets, e-mails, the vault and the home path masked."""
    flat = " ".join(str(text or "").replace("\x00", "").split())
    flat = flat.replace(vault_mount(env), "[vault]").replace(str(user_home(env)), "~")
    clean = _house().redact(flat, len(flat) + 1) if flat else ""
    return clean[-limit:]
