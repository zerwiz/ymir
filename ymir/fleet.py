"""`ymir fleet collect` — a capability record for every seat that answers, held on this machine (plan 386).

Each seat measures only itself, and `state/` is not shared through the home. This verb asks every seat the registry
gives a road to (the measurer and the ssh road are `bin/fleet/registry_derive.py`'s) and keeps the answers under
`<state>/fleet/capability/`, which `bin/fleet/machine-record.sh show` reads. It writes nothing else.
"""
from __future__ import annotations

import importlib.util
import json
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from ymir.resolve import Resolver


def _derive(root: Path):
    spec = importlib.util.spec_from_file_location("registry_derive", root / "bin/fleet/registry_derive.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def collect(resolver: Resolver) -> list[tuple[str, str]]:
    """-> [(seat, verdict)] · verdict: up | dark | unread — <why>. A silent seat keeps its old record."""
    root = resolver.root()
    derive = _derive(root)
    hosts = resolver.fleet().hosts
    here = resolver.hostname
    store = Path(derive.store_dir(str(root)) or resolver.state_dir() / "fleet" / "capability")
    try:
        models = json.loads((resolver.data_dir() / "fleet-models.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        models = {}
    key = derive.rail_key(str(root), models)
    ssh = derive.ssh_command(str(root))
    seats = {name: row for name, row in hosts.items() if name != here and derive.roads(name, row)}
    seats[here] = hosts.get(here, {})

    def one(name: str) -> tuple[str, str]:
        env = {"YMIR_SEAT": name, "LLAMA_SWAP_API_KEY": key}
        if os.environ.get("YMIR_RAIL_PORTS"):
            env["YMIR_RAIL_PORTS"] = os.environ["YMIR_RAIL_PORTS"]
        verdict, record = derive.ask(str(root), name, seats[name], env, ssh, here)
        if record:
            store.mkdir(parents=True, exist_ok=True)
            temp = store / f"{name}.json.tmp"
            temp.write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8")
            os.replace(temp, store / f"{name}.json")
        return name, verdict.replace("unread:", "unread — ")

    with ThreadPoolExecutor(max_workers=8) as pool:
        return list(pool.map(one, sorted(seats)))
