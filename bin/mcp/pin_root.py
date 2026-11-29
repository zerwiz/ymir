#!/usr/bin/env python3
"""pin_root.py — the tree the MCP runs the house's doors from, asked at every use (plan 395 item 3).

A server started from a release kept running that release's scripts after `release.sh flip`, until the harness was
restarted. When the server was started from a release that the pin's releases folder holds, each use now follows the
pin (`YMIR_RUNTIME_DIR`, else ~/ymir-runtime). A server started from a checkout or a worktree stays with its own tree:
somebody testing a change must not be handed the pinned code instead.

The server's own Python and its tool list are still those it started with; only the doors it runs are followed.
"""
import os
from pathlib import Path


def current_tree(started: Path, pin: Path | None = None) -> Path:
    pin = pin or Path(os.environ.get("YMIR_RUNTIME_DIR") or Path.home() / "ymir-runtime")
    try:
        now = pin.resolve()
    except OSError:
        return started
    same_shelf = started.parent == now.parent and now.parent.name == "releases"
    return now if same_shelf and (now / "bin" / "mcp" / "ymir-mcp.py").is_file() else started


class PinRoot(os.PathLike):
    """Stands where a Path stood: `ROOT / "bin"`, `str(ROOT)` and `Path(ROOT)` each ask the pin again."""

    def __init__(self, started: Path, pin: Path | None = None):
        self._started, self._pin = started, pin

    def now(self) -> Path:
        return current_tree(self._started, self._pin)

    def __truediv__(self, other) -> Path:
        return self.now() / other

    def __fspath__(self) -> str:
        return str(self.now())

    def __str__(self) -> str:
        return str(self.now())

    def __getattr__(self, name):
        return getattr(self.now(), name)
