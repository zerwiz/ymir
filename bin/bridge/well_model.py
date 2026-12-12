#!/usr/bin/env python3
"""well_model.py — one embedding model per process for the well's doors, and it rests when nobody asks.

WHY (plan 409 §5, 2026-12-12). The engram engine builds its own embedding model for every `Engram`
instance, and both of the well's doors keep one instance per agent scope: the HTTP bridge
(`bin/bridge/mimir-bridge.py`) and the MCP door (`engram-mcp`, unit `well-mcp`). So every agent that
wrote to the well loaded its own copy, about 126 MB and a thread pool each: the bridge held 650 MB
on a 28-core seat and 665 MB on the heart, and well-mcp peaked at 488 MB.

`install()` replaces the engine's `Embedder` with a factory that hands every `Engram` in the
process ONE shared embedder per model name. That embedder:

- caps the model's ONNX threads (`MIMIR_EMBED_THREADS`, default 4; 0 keeps the engine's default);
- notes when it was last used, and `unload_if_idle()` lets the model go after
  `MIMIR_EMBED_IDLE_S` seconds unused (default 600; 0 = never), handing the freed memory back with
  `malloc_trim`. The next embed loads it again, in about 0.2 s;
- is the engine's own class underneath, so it embeds under the engine's own lock: taking that lock
  to let the model go means no embed is in flight.

It also caps the thread pools the engine's native libraries start at import, one per core each
(OpenBLAS in numpy, rayon in the tokenizer), where the seat has not set its own. So `install()` is
called BEFORE `engram` is imported.

Stdlib only; the engine is imported inside `install()`.
"""

from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print('well_model.py — one embedding model per process for the well\'s doors, and it rests when nobody asks.')
    raise SystemExit(0)

import ctypes
import gc
import os
import threading
import time

_state: dict = {"models": {}, "installed": False}
_lock = threading.Lock()


def embed_threads() -> int | None:
    """ONNX intra-op threads for the model. fastembed's default is one per core (28 on a 28-core
    seat, each with its own arena) to embed one short sentence at a time; four is as fast here."""
    raw = os.environ.get("MIMIR_EMBED_THREADS", "4").strip()
    try:
        n = int(raw)
    except ValueError:
        return 4
    return n if n > 0 else None


def idle_seconds() -> float:
    """How long the model may sit unused before it is let go (0 = never)."""
    try:
        return max(0.0, float(os.environ.get("MIMIR_EMBED_IDLE_S", "600")))
    except ValueError:
        return 600.0


def install():
    """Make every Engram in this process share one resting embedder per model. Idempotent."""
    os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
    os.environ.setdefault("RAYON_NUM_THREADS", "2")
    if _state["installed"]:
        return
    import engram.core as core  # noqa: PLC0415  (after the thread caps are set)

    base = core.Embedder

    class RestingEmbedder(base):  # type: ignore[misc, valid-type]
        """The engine's embedder, shared, with a clock on its last use."""

        def __init__(self, *args, **kwargs):
            threads = embed_threads()
            if threads and "threads" not in kwargs:
                try:
                    super().__init__(*args, threads=threads, **kwargs)
                except TypeError:  # an older engine without the threads knob
                    super().__init__(*args, **kwargs)
            else:
                super().__init__(*args, **kwargs)
            self.used = time.monotonic()

        def embed(self, text):
            self.used = time.monotonic()
            return super().embed(text)

        def embed_batch(self, texts):
            self.used = time.monotonic()
            return super().embed_batch(texts)

    def shared(*args, **kwargs):
        key = (args[0] if args else kwargs.get("model_name"), embed_threads())
        with _lock:
            emb = _state["models"].get(key)
            if emb is None:
                emb = _state["models"][key] = RestingEmbedder(*args, **kwargs)
            return emb

    core.Embedder = shared
    _state["installed"] = True


def models() -> list:
    """The shared embedders this process holds (one per model name)."""
    return list(_state["models"].values())


def unload_if_idle(now: float | None = None) -> int:
    """Let every model nobody used for `idle_seconds()` go. Returns how many were let go."""
    idle = idle_seconds()
    if not idle:
        return 0
    now = time.monotonic() if now is None else now
    freed = 0
    for emb in models():
        if getattr(emb, "_model", None) is None or now - getattr(emb, "used", now) < idle:
            continue
        lock = getattr(emb, "_lock", None) or threading.Lock()
        with lock:
            emb._model = None
        freed += 1
    if freed:
        gc.collect()
        try:
            ctypes.CDLL("libc.so.6").malloc_trim(0)   # hand the freed arena back to the box
        except (OSError, AttributeError):
            pass
    return freed


def start_keeper(every: float = 60.0) -> threading.Thread:
    """A daemon thread that lets an idle model go; it never takes the process down with it."""
    def run() -> None:
        while True:
            time.sleep(every)
            try:
                unload_if_idle()
            except Exception as exc:  # noqa: BLE001
                print(f"[well-model] could not let the model rest: {exc}", flush=True)
    t = threading.Thread(target=run, name="well-model-rest", daemon=True)
    t.start()
    return t
