#!/usr/bin/env python3
# card:
#   id: voice-card
#   does: say whether the voice engine may hold the compute card, or must give it to the model rail
#   when: voice engine out of memory; rail cannot load a model while the voice is up
#   run: python3 bin/voice/voice-card.py fits
#   effect: read, gpu
#   reason: one answer shared by the voice door, the idle watcher and the gate; card-guard names capability cards, not the card
# end card
"""voice-card.py — may the voice engine hold this machine's compute card? (plan 423)

  voice-card.py fits     exit 0 when the engine would fit now; else 1, with one line saying why
  voice-card.py yield    exit 0 when a running engine must give the card up to the model rail; else 1
    --held               a call is on the engine: yield only if the loading model cannot fit beside it

THE RAIL WINS. The model rail's biggest preset and the voice do not fit on one card together, so the voice never
takes room a rail model needs: it does not start while the rail is loading or the card is short, and it lets go
when the rail starts loading. Nothing here stops, unloads or signals a rail model.

Env: YMIR_VOICE_VRAM_MIB (room one start needs; default 1024 MiB, plus 1024 per pipeline) · YMIR_VOICE_RAIL_URL (default
http://127.0.0.1:8080; empty = no rail here) · YMIR_VOICE_HEAD_KEY_PROVIDER (provider in ~/.pi/agent/auth.json;
no default: unset sends no key, and a rail that asks for one keeps the engine down). Each is read from the
environment, else ~/.config/ymir/voice.env.
A machine with no nvidia-smi has no card to guard: it fits, and nothing yields.
"""
# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print('voice-card.py — card: id: voice-card does: say whether the voice engine may hold the compute card, or must give it to the model rail when: voice engine out of…')
    raise SystemExit(0)
import glob
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from voice_env import load_machine_env  # noqa: E402

HEADROOM_MIB = 1024  # a model's context and compute buffers on top of its weights, at the least


class RailRefused(Exception):
    """The rail asked for a key we do not have: whether it is loading cannot be told."""


def need_mib() -> int:
    # measured on a 16 GiB card (plan 423): 1,746 MiB with one pipeline, 2,868 with two
    return int(os.environ.get("YMIR_VOICE_VRAM_MIB") or 1024 * (1 + int(os.environ.get("YMIR_VOICE_PIPELINES") or 1)))


def _smi(*args: str) -> list[str]:
    r = subprocess.run(["nvidia-smi", *args, "--format=csv,noheader,nounits"], capture_output=True, text=True, timeout=10)
    if r.returncode != 0:
        raise OSError(r.stderr.strip() or "nvidia-smi failed")
    return [line.strip() for line in r.stdout.splitlines() if line.strip()]


def loading_model() -> dict | None:
    """The rail model being loaded this moment, or None (also when no rail answers)."""
    url = os.environ.get("YMIR_VOICE_RAIL_URL", "http://127.0.0.1:8080")
    if not url:
        return None
    provider = os.environ.get("YMIR_VOICE_HEAD_KEY_PROVIDER") or ""
    headers = {}
    try:
        with open(os.path.expanduser("~/.pi/agent/auth.json"), encoding="utf-8") as f:
            key = (json.load(f).get(provider) or {}).get("key") if provider else None
        if key:
            headers["Authorization"] = f"Bearer {key}"
    except (OSError, ValueError, AttributeError):
        pass
    try:
        with urllib.request.urlopen(urllib.request.Request(f"{url}/v1/models", headers=headers), timeout=2) as r:
            models = json.load(r).get("data") or []
    except urllib.error.HTTPError as e:
        if e.code not in (401, 403):
            return None
        named = f"YMIR_VOICE_HEAD_KEY_PROVIDER={provider} has no working key" if provider else "YMIR_VOICE_HEAD_KEY_PROVIDER is unset"
        raise RailRefused(f"the model rail asks for a key and {named}: set it in ~/.config/ymir/voice.env") from e
    except Exception:
        return None
    for m in models:
        if (m.get("status") or {}).get("value") == "loading":
            return m
    return None


def weights_mib(model: dict) -> int:
    """The size on disk of the weights a loading model names (every shard, the draft and the projector)."""
    args = (model.get("status") or {}).get("args") or []
    total = 0
    for flag, value in zip(args, args[1:]):
        if flag not in ("--model", "-m", "--model-draft", "-md", "--mmproj"):
            continue
        shards = glob.glob(re.sub(r"-\d{5}-of-(\d{5})\.gguf$", r"-*-of-\1.gguf", value)) or [value]
        total += sum(os.path.getsize(p) for p in shards if os.path.exists(p))
    return total // (1024 * 1024)


def others_mib() -> int:
    """What the card holds for programs that are neither the rail nor the voice (the desktop, dictation, training)."""
    total = 0
    for line in _smi("--query-compute-apps=process_name,used_memory"):
        name, _, used = line.rpartition(",")
        if "llama" not in name and "s2s" not in name and used.strip().isdigit():
            total += int(used.strip())
    return total


def fits() -> tuple[bool, str]:
    try:
        free = int(_smi("--query-gpu=memory.free")[0])
    except (OSError, ValueError, IndexError, subprocess.TimeoutExpired):
        return True, "no card to guard"
    try:
        model = loading_model()
    except RailRefused as why:
        return False, str(why)
    if model:
        return False, f"the model rail is loading {model.get('id')}; the rail wins"
    if free < need_mib():
        return False, f"the card has {free} MiB free and the voice needs {need_mib()}; the rail wins"
    return True, f"{free} MiB free on the card"


def must_yield(held: bool) -> tuple[bool, str]:
    try:
        model = loading_model()
    except RailRefused as why:
        return False, str(why)
    if not model:
        return False, "the rail is not loading"
    if not held:
        return True, f"the rail is loading {model.get('id')} and no call is held"
    try:
        total = int(_smi("--query-gpu=memory.total")[0])
        room = total - others_mib()
    except (OSError, ValueError, IndexError, subprocess.TimeoutExpired):
        return False, "no card to read"
    weights = weights_mib(model)
    if weights + need_mib() + HEADROOM_MIB > room:
        return True, f"{model.get('id')} needs the card ({weights} MiB of weights, {room} MiB of room): the call moves on"
    return False, f"{model.get('id')} fits beside the call"


def main(argv: list[str]) -> int:
    if not argv or argv[0] not in ("fits", "yield"):
        print(__doc__)
        return 2
    load_machine_env()
    ok, why = fits() if argv[0] == "fits" else must_yield("--held" in argv)
    print(why)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
