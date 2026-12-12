#!/usr/bin/env bash
# The well bridge holds ONE embedding model, lets it rest when idle, and reads only the new tail of its log (plan 409 §5).
#
# Measured 2026-12-12: the bridge held 650 MB on a 28-core seat and 665 MB on the heart. The engine builds an
# embedding model per Engram instance, and the bridge keeps one instance per agent scope, so every agent that
# wrote to the well loaded its own copy (about 126 MB and a 28-thread pool each). Now:
#   1. every scope shares one embedder, so a fourth writer costs nothing;
#   2. the model's ONNX threads are capped (MIMIR_EMBED_THREADS, default 4);
#   3. a model nobody asked for MIMIR_EMBED_IDLE_S seconds is let go, and the next embed loads it again;
#   4. the dedup hashes read only the bytes appended since the last look; a replaced log is read whole.
# Hermetic: a stand-in `engram` package counts model loads; no model, no network.
# The live half runs where the engine is installed (YMIR_ENGRAM_PYTHON, else python3.12): it raises the real bridge on a
# scratch store and holds it to its budget line in units.yaml. Where the engine is missing it says so and skips.
set -u
root="$(cd "$(dirname "$0")/../../.." && pwd)"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
mkdir -p "$t/stub/engram" "$t/live" "$t/home/hodd/memory/well"
cat > "$t/stub/engram/core.py" <<'PY'
import threading
LOADS = []
DEFAULT_MODEL = "m"
class Embedder:
    def __init__(self, model_name=DEFAULT_MODEL, cache_size=8, threads=None):
        self._model = None; self._threads = threads; self._lock = threading.Lock()
    def embed(self, text):
        with self._lock:
            if self._model is None:
                LOADS.append(self._threads); self._model = object()
            return [0.0]
    def embed_batch(self, texts):
        return [self.embed(t) for t in texts]
class Engram:
    def __init__(self, path=":memory:", embedder_model=DEFAULT_MODEL, agent_id=None, **kw):
        self._embedder = Embedder(embedder_model); self.agent_id = agent_id
PY
printf 'from .core import Engram\n' > "$t/stub/engram/__init__.py"
cat > "$t/run.py" <<'PY'
import importlib.util, json, os, sys
root = sys.argv[1]
spec = importlib.util.spec_from_file_location("bridge", f"{root}/bin/bridge/mimir-bridge.py")
b = importlib.util.module_from_spec(spec); spec.loader.exec_module(b)
import engram.core as engram
wm = b.well_model
out = {}
scopes = [b.engine(a) for a in (None, "kaia", "forseti", "huginn")]
for e in scopes: e._embedder.embed("x")
out["one_embedder"] = len({id(e._embedder) for e in scopes}) == 1
out["loads"] = len(engram.LOADS)
out["threads"] = engram.LOADS[0]
emb = scopes[0]._embedder
emb.used -= 30
out["kept_while_fresh"] = not wm.unload_if_idle()
emb.used -= 10_000
out["let_go_when_idle"] = wm.unload_if_idle() == 1 and emb._model is None
scopes[2]._embedder.embed("y")
out["reloads"] = len(engram.LOADS) == 2
# the log: an outside writer appends, the bridge sees it, and reads only the tail
log = b.LOG
log.write_text(json.dumps({"hash": "a"}) + "\n" + json.dumps({"hash": "b"}) + "\n")
out["first_read"] = sorted(b._log_hashes()) == ["a", "b"]
first = b._log_state["offset"]
with log.open("a") as fh: fh.write(json.dumps({"hash": "c"}) + "\n" + '{"hash": "d"')
out["tail_read"] = "c" in b._log_hashes() and "d" not in b._log_hashes() and b._log_state["offset"] > first
with log.open("a") as fh: fh.write("}\n")
out["half_line_finished"] = "d" in b._log_hashes()
tmp = log.with_suffix(".new"); tmp.write_text(json.dumps({"hash": "z"}) + "\n"); os.replace(tmp, log)
out["replaced_log_read_whole"] = sorted(b._log_hashes()) == ["z"]
out["appended_once"] = b.append_log("new text", None, None, 0.5, 0.5, "kaia", None) and \
    not b.append_log("new text", None, None, 0.5, 0.5, "kaia", None)
print(json.dumps(out))
PY
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; fail=1; }
res="$(cd "$t" && PYTHONPATH="$t/stub" YMIR_HOME="$t/home" ENGRAM_DB="$t/home/hodd/memory/kaia.engram" \
       MIMIR_EMBED_IDLE_S=600 python3 "$t/run.py" "$root" 2>&1 | tail -1)"
want() { printf '%s' "$res" | grep -q "\"$1\": $2" && ok "$3" || bad "$3 ($res)"; }
want one_embedder true "four agent scopes share one embedder"
want loads 1 "four scopes load the model once"
want threads 4 "the model's threads are capped at 4 by default"
want kept_while_fresh true "a model used 30 s ago is kept"
want let_go_when_idle true "a model idle past MIMIR_EMBED_IDLE_S is let go"
want reloads true "the next embed loads it again"
want first_read true "the log's hashes are read"
want tail_read true "an outside append is read from the last offset, a half line is left"
want half_line_finished true "the half line is read once it is finished"
want replaced_log_read_whole true "a replaced log is read whole"
want appended_once true "an episode is appended once, never twice"
# the budget is declared where the unit is declared
grep -qE 'name: mimir, .*budget: \{ *memory_mb: *[0-9]+' "$root/.agents/config/units.yaml" \
  && ok "mimir declares its budget in units.yaml" || bad "mimir has no budget line in units.yaml"
# ── the live half: the real engine, held to the budget line ─────────────────────
py="${YMIR_ENGRAM_PYTHON:-python3.12}"
budget="$(grep -E 'name: mimir,' "$root/.agents/config/units.yaml" | sed -nE 's/.*memory_mb: *([0-9]+).*idle_cpu_pct: *([0-9.]+).*/\1 \2/p')"
if ! (cd "$t/live" && "$py" -c 'import engram, fastembed' >/dev/null 2>&1); then
  printf 'ok - # SKIP the live budget: the engram engine is not installed here\n'
elif [ -z "$budget" ]; then
  bad "no budget numbers to hold the live bridge to"
else
  read -r mem_mb cpu_pct <<<"$budget"
  cat > "$t/live/live.py" <<'PY'
import importlib.util, json, os, sys, time
root = sys.argv[1]
def rss(): return int([l for l in open("/proc/self/status") if l.startswith("VmRSS")][0].split()[1]) // 1024
def cpu(): t = os.times(); return t.user + t.system
spec = importlib.util.spec_from_file_location("bridge", f"{root}/bin/bridge/mimir-bridge.py")
b = importlib.util.module_from_spec(spec); spec.loader.exec_module(b)
for scope in (None, "kaia", "forseti", "huginn", "sindri"):
    b.engine(scope)._embedder.embed(f"what does {scope} remember about the budgets")
in_use = rss(); time.sleep(2)   # the ONNX pool spins for a moment after the last embed
c0, w0 = cpu(), time.monotonic(); time.sleep(5); idle_cpu = 100 * (cpu() - c0) / (time.monotonic() - w0)
for emb in b.well_model.models(): emb.used -= 10_000
b.well_model.unload_if_idle(); rested = rss()
print(json.dumps({"in_use": in_use, "rested": rested, "idle_cpu": round(idle_cpu, 2)}))
PY
  live="$(cd "$t/live" && YMIR_HOME="$t/home" ENGRAM_DB="$t/home/hodd/memory/live.engram" ENGRAM_LOG="$t/live.jsonl" \
          "$py" "$t/live/live.py" "$root" 2>/dev/null | tail -1)"
  read -r in_use rested idle_cpu <<<"$(printf '%s' "$live" | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d["in_use"],d["rested"],d["idle_cpu"])' 2>/dev/null)"
  if [ -z "${in_use:-}" ]; then bad "the live bridge did not answer ($live)"
  else
    [ "$in_use" -le "$mem_mb" ] && ok "five scopes in use hold ${in_use} MB, inside the ${mem_mb} MB budget" \
      || bad "five scopes in use hold ${in_use} MB, over the ${mem_mb} MB budget"
    [ "$rested" -lt "$in_use" ] && ok "a rested bridge holds ${rested} MB, less than in use" || bad "the rest freed nothing (${rested} MB)"
    python3 -c "import sys; sys.exit(0 if $idle_cpu <= $cpu_pct else 1)" && ok "idle CPU ${idle_cpu}% of a core, inside ${cpu_pct}%" \
      || bad "idle CPU ${idle_cpu}% of a core, over ${cpu_pct}%"
  fi
fi
exit "$fail"
