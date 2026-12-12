#!/usr/bin/env python3
"""well-mcp-serve.py — the well's MCP door (the engine's engram-mcp) with one embedding model that rests.

WHY (plan 409 §5, 2026-12-12). `well-mcp` ran the engine's own `engram-mcp` under mcp-proxy. Its pool
keeps one Engram per agent scope, and the engine builds an embedding model per Engram, so the door
peaked at 488 MB on the heart, beside the bridge's own copy of the same model. This runs the same
server, with the same tools and arguments, after `bin/bridge/well_model.py` has made every scope share
one model with capped threads that is let go after `MIMIR_EMBED_IDLE_S` seconds unused.

Usage (as engram-mcp): well-mcp-serve.py --db <path.engram> [engram-mcp's own flags]
Started by `well-mcp-serve.sh`, which finds the engine's interpreter.
"""

from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("well-mcp-serve.py — the well's MCP door (the engine's engram-mcp) with one embedding model that rests.")
    raise SystemExit(0)

import importlib.util
import sys
from pathlib import Path


def well_model():
    spec = importlib.util.spec_from_file_location("well_model", Path(__file__).resolve().parent / "well_model.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def main() -> int:
    wm = well_model()
    wm.install()                      # before the engine's server builds its first Engram
    wm.start_keeper()
    from engram.mcp_server import main as serve  # noqa: PLC0415
    sys.argv[0] = "engram-mcp"
    return serve() or 0


if __name__ == "__main__":
    sys.exit(main())
