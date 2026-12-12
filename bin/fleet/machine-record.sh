#!/usr/bin/env bash
# machine-record.sh — what THIS machine can run, measured and written as one record (plan 386, phase 1).
#
#   machine-record.sh write                   measure and write <state>/fleet/capability/<host>.json
#   machine-record.sh print                   measure and print the record, writing nothing. It also runs fed on
#                                             stdin (`ssh <seat> bash -s -- print`), which is how
#                                             `registry-check.sh derive` asks another seat
#   machine-record.sh show                    every record this machine can read
#   machine-record.sh fit [vram=<MiB>] [harness=<name>] [model=<provider/model>] [disk=<GiB>] [always-on]
#                                             the machines whose record meets every need
#
# Nothing is typed by hand and no machine, count or role is assumed: the name comes from the host, roles from the
# fleet registry in the home, models from bin/model/catalog.sh, the rail from its own /v1/models on loopback, the
# card from nvidia-smi. A thing that cannot be read is left empty and named in `unread`, never guessed.
#
# Env: YMIR_SEAT · YMIR_STATE_DIR · YMIR_MACHINE_NVIDIA_SMI · YMIR_MACHINE_CATALOG · YMIR_FLEET_REGISTRY
#      YMIR_RAIL_PORTS (default "8080 8090 11434") · LLAMA_SWAP_API_KEY (else read from the vault)

# card:
#   id: machine-record
#   does: record what each machine can run and say which machines fit a job
#   when: which machine can run this; where should this job go; gpu and models per machine
#   run: bin/fleet/machine-record.sh fit vram=<MiB> harness=<name>
#   effect: read, write
#   test: bin/fleet/tests/test_job.sh
# end card
set -u
_self="${BASH_SOURCE[0]:-}"
if [ -n "$_self" ] && [ -f "$_self" ]; then
  ROOT="$(CDPATH='' cd "$(dirname "$_self")/../.." && pwd)"
else  # fed on stdin: the tree this seat runs from
  ROOT="$HOME/ymir-runtime"; [ -d "$ROOT/bin" ] || ROOT="$HOME/ymir"
fi
STATE="${YMIR_STATE_DIR:-}"
if [ -z "$STATE" ] && [ "${1:-}" != print ]; then
  # shellcheck disable=SC1091
  . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null && hoard_state_dir STATE 2>/dev/null
fi
[ -n "$STATE" ] || [ "${1:-}" = print ] || { echo "machine-record: the state dir did not resolve (set YMIR_STATE_DIR)" >&2; exit 3; }
_HOME_DIR=""; . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null && ymir_home_root _HOME_DIR 2>/dev/null
REG="${YMIR_FLEET_REGISTRY:-${_HOME_DIR:-/nonexistent}/hodd/data/fleet.json}"
if [ -z "${LLAMA_SWAP_API_KEY+x}" ] && [ -r "$ROOT/bin/vault/hodd.sh" ]; then
  LLAMA_SWAP_API_KEY="$(bash "$ROOT/bin/vault/hodd.sh" get secrets/platform.env LLAMA_SWAP_API_KEY 2>/dev/null)" || LLAMA_SWAP_API_KEY=""
  export LLAMA_SWAP_API_KEY
fi
case "${1:-}" in
  write|print|show|fit)
    exec env MR_ROOT="$ROOT" MR_DIR="$STATE/fleet/capability" MR_REG="$REG" python3 - "$@" <<'PY'
import json, os, shutil, subprocess, sys, time, urllib.error, urllib.request
root, store, reg = os.environ["MR_ROOT"], os.environ["MR_DIR"], os.environ["MR_REG"]
verb, needs = sys.argv[1], sys.argv[2:]

def run(argv):
    try:
        r = subprocess.run(argv, capture_output=True, text=True, timeout=90)
        return r.returncode, r.stdout
    except (OSError, subprocess.TimeoutExpired):
        return 127, ""

def rail_models():
    """The ids the rails on this machine serve, or None when none answered or one refused the key."""
    key = os.environ.get("LLAMA_SWAP_API_KEY")
    found, answered, locked = set(), False, False
    for port in os.environ.get("YMIR_RAIL_PORTS", "8080 8090 11434").split():
        req = urllib.request.Request(f"http://127.0.0.1:{int(port)}/v1/models")
        if key:
            req.add_header("Authorization", "Bearer " + key)
        try:
            with urllib.request.urlopen(req, timeout=8) as res:
                found.update(m["id"] for m in json.load(res)["data"])
                answered = True
        except urllib.error.HTTPError as e:
            locked = locked or e.code in (401, 403)
        except Exception:
            pass  # nothing there, or not a model server
    return sorted(found) if answered and not locked else None

def measure():
    home = os.path.expanduser("~")
    # a shell with no login (ssh, a unit) misses the user's own bin folders, where the harnesses live
    path = os.pathsep.join([os.environ.get("PATH", "")] + [os.path.join(home, d) for d in (
        ".pi/agent/bin", ".local/bin", ".bun/bin", ".local/share/mise/shims", ".npm-global/bin")])
    host = os.environ.get("YMIR_SEAT") or os.uname().nodename.split(".")[0]
    unread = []
    try:
        roles = json.load(open(reg))["hosts"][host]["roles"]
    except (OSError, ValueError, KeyError, TypeError):
        roles = []
        unread.append("roles")
    smi = os.environ.get("YMIR_MACHINE_NVIDIA_SMI") or shutil.which("nvidia-smi")
    gpus = []
    if smi:
        rc, out = run([smi, "--query-gpu=name,memory.total", "--format=csv,noheader,nounits"])
        for line in out.splitlines() if rc == 0 else []:
            name, _, mib = line.rpartition(",")
            if mib.strip().isdigit():
                gpus.append({"name": name.strip(), "vram_mib": int(mib)})
        if rc != 0:
            unread.append("gpus")
    else:
        unread.append("gpus")  # no reader here: not the same as "no GPU"
    rc, out = run(["bash", os.environ.get("YMIR_MACHINE_CATALOG") or f"{root}/bin/model/catalog.sh"])
    models = []
    for line in out.splitlines() if rc == 0 else []:
        cells = [c.strip().strip('"') for c in line.strip().split(",")]
        if line.startswith("  ") and len(cells) >= 2 and cells[0] and cells[1]:
            models.append(f"{cells[0]}/{cells[1]}")
    if not models:
        unread.append("models")
    rail = rail_models()
    if rail is None:
        unread.append("rail")
    return {"host": host, "at": int(time.time()), "roles": roles, "always_on": "heart" in roles,
            "gpus": gpus, "harnesses": [h for h in ("claude", "codex", "hermes", "opencode", "pi") if shutil.which(h, path=path)],
            "rail": rail, "pin": any(os.path.isdir(os.path.join(home, d, "bin")) for d in ("ymir-runtime", "ymir")),
            "disk_free_gib": shutil.disk_usage(os.path.expanduser("~")).free // 2**30,
            "models": sorted(set(models)), "unread": unread}

def records():
    out = []
    for name in sorted(os.listdir(store)) if os.path.isdir(store) else []:
        if name.endswith(".json"):
            try:
                out.append(json.load(open(os.path.join(store, name))))
            except ValueError:
                print(f"machine-record: {name} does not parse — skipped", file=sys.stderr)
    return out

def meets(r, need):
    key, _, val = need.partition("=")
    if key == "vram":
        return any(g["vram_mib"] >= int(val) for g in r.get("gpus", []))
    if key == "harness":
        return val in r.get("harnesses", [])
    if key == "model":
        return val in r.get("models", [])
    if key == "disk":
        return r.get("disk_free_gib", 0) >= int(val)
    if need == "always-on":
        return r.get("always_on", False)
    sys.exit(f"machine-record: unknown need '{need}' (vram= harness= model= disk= always-on)")

if verb == "print":
    print(json.dumps(measure()))
    sys.exit(0)
if verb == "write":
    rec = measure()
    os.makedirs(store, exist_ok=True)
    path = os.path.join(store, f"{rec['host']}.json")
    with open(path + ".tmp", "w") as fh:
        json.dump(rec, fh, indent=2); fh.write("\n")
    os.replace(path + ".tmp", path)
    print(f"machine-record: wrote {path}" + (f" (unread: {', '.join(rec['unread'])})" if rec["unread"] else ""))
    sys.exit(0)
rows = records()
if verb == "fit":
    rows = [r for r in rows if all(meets(r, n) for n in needs)]
print(f"machines[{len(rows)}]{{host,age_min,roles,vram_mib,harnesses,models,disk_free_gib,unread}}:")
for r in rows:
    cells = (r["host"], (int(time.time()) - r["at"]) // 60, " ".join(r["roles"]),
             " ".join(str(g["vram_mib"]) for g in r["gpus"]), " ".join(r["harnesses"]), len(r["models"]),
             r["disk_free_gib"], " ".join(r["unread"]))
    print("  " + ",".join(f'"{c}"' for c in cells))
sys.exit(0 if rows else 1)
PY
    ;;
  -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
esac
