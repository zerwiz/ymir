#!/usr/bin/env python3
"""registry_derive.py — the fleet registry, derived from the capability records (`registry-check.sh derive`).

    registry-check.sh derive              ask every seat with a road for its record, print the diff for the home
    registry-check.sh derive --write      the same, and write the two files (the operator commits them)
    registry-check.sh derive --only <seat>[,<seat>]

Nothing is measured here. `bin/fleet/machine-record.sh` is the one measurer: this door runs it on each seat
(over ssh, fed on stdin, so the seat needs no new release), keeps the record it answers with under
<state>/fleet/capability/, and derives:

  hodd/data/fleet.json          `state` (up | dark), `gpu`, `roles`, `measured`
  hodd/data/fleet-models.json   the seat's `gpu`, `models` (the rail's; a kept model keeps its settings), `dark`

Roles: `forge` is derived — a card of at least YMIR_FORGE_MIN_VRAM_MIB whose rail serves models. `dev` is added
to a seat that holds a Ymir tree and pi and is not the heart, a hand or rented; it is never taken away. Every
other role is a decision, not a measurement, and is left as it is.

A thing the record names `unread` is left as it was. A refused ssh key is not a dark machine, and neither is
silence from a row that names no tailnet road.

Env: YMIR_FORGE_MIN_VRAM_MIB · YMIR_RAIL_PORTS · YMIR_ROAD_SSH · YMIR_ROAD_CONNECT_TIMEOUT · LLAMA_SWAP_API_KEY
     YMIR_STATE_DIR
"""
import argparse, copy, datetime, difflib, json, os, shlex, subprocess, sys

FILES = ("hodd/data/fleet.json", "hodd/data/fleet-models.json")


def say(line):
    print("registry-derive: " + line, file=sys.stderr)


def shell(root, script, *args):
    return subprocess.run(["bash", "-c", script, "-", *args], capture_output=True, text=True, cwd=root)


def rail_key(root, models_doc):
    """The fleet's one rail key, from the environment or the vault of the machine running this."""
    spec = models_doc.get("key") or {}
    name = spec.get("env") or "LLAMA_SWAP_API_KEY"
    if name in os.environ:
        return os.environ[name]
    vault = spec.get("vault", "")
    if not vault:
        return ""
    vault = vault[len("hodd/"):] if vault.startswith("hodd/") else vault
    sys.path.insert(0, os.path.join(root, "bin", "vault"))
    import hodd_read
    return hodd_read.read_key(name, vault).strip()


def ssh_command(root):
    argv = [os.environ.get("YMIR_ROAD_SSH") or "ssh", "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=" + os.environ.get("YMIR_ROAD_CONNECT_TIMEOUT", "5"),
            "-o", "StrictHostKeyChecking=accept-new"]
    # a seat in userspace networking reaches the tailnet only through its proxy command (road-lib.sh)
    r = shell(root, '. "$1" && road_proxy_command', os.path.join(root, "bin/fleet/road-lib.sh"))
    if r.stdout.strip():
        argv += ["-o", "ProxyCommand=" + r.stdout.strip()]
    return argv


def store_dir(root):
    state = os.environ.get("YMIR_STATE_DIR")
    if not state:
        state = shell(root, '. bin/vault/hoard-lib.sh && hoard_state_dir S && printf %s "$S"').stdout.strip()
    return os.path.join(state, "fleet", "capability") if state else ""


def roads(name, row):
    """The ssh targets of a row, best first: the operator's ssh alias, then the roads the registry names."""
    # A host the operator marks `ours: false` (a separate seat, e.g. a rented
    # host) is not measured by this house: its key is not ours to hold and a
    # refused key must not read as an `unread` fleet failure (2026-12-15).
    if row.get("ours") is False:
        return []
    named = [row.get(k) for k in ("tailnet", "lan", "address")]
    named = [a for a in named if a and a != "dynamic"]
    if not named:
        return []
    user = row.get("user") or row.get("ssh_user")
    return [name] + [(user + "@" + a) if user else a for a in named]


def parse(out):
    rec = json.loads(out.strip().splitlines()[-1])
    if not isinstance(rec.get("unread"), list):
        raise ValueError("not a capability record")
    return rec


def ask(root, name, row, env, ssh, here):
    """-> (verdict, record). verdict: up | dark | unread:<why>"""
    measurer = os.path.join(root, "bin/fleet/machine-record.sh")
    if name == here:
        r = subprocess.run(["bash", measurer, "print"], capture_output=True, text=True, timeout=200,
                           env=dict(os.environ, **env))
        try:
            return "up", parse(r.stdout)
        except (ValueError, IndexError):
            return "unread:machine-record.sh failed here", None
    # the key travels on stdin with the script, never in an argument list
    script = "".join(f"export {k}={shlex.quote(v)}\n" for k, v in env.items()) + open(measurer).read()
    refused = broken = False
    for target in roads(name, row):
        port = ["-p", str(row["ssh_port"])] if row.get("ssh_port") and target != name else []
        try:
            r = subprocess.run(ssh + port + [target, "bash", "-s", "--", "print"], input=script,
                               capture_output=True, text=True, timeout=200)
        except subprocess.TimeoutExpired:
            continue
        if r.returncode == 0:
            try:
                return "up", parse(r.stdout)
            except (ValueError, IndexError):
                broken = True
        elif r.returncode != 255:
            broken = True
        elif "Permission denied" in r.stderr or "Host key verification failed" in r.stderr:
            refused = True
    if broken:
        return "unread:it answered ssh but machine-record.sh failed there", None
    if refused:
        return "unread:ssh refused this machine's key — the seat may well be up", None
    if not row.get("tailnet"):
        return "unread:no answer, and the row names no tailnet road to prove it dark", None
    return "dark", None


def roles_from(row, rec, min_vram):
    roles = list(row.get("roles") or [])
    forge = None  # None = not measured, leave as it is
    if "gpus" not in rec["unread"]:
        if max((g["vram_mib"] for g in rec.get("gpus", [])), default=0) < min_vram:
            forge = False
        elif rec.get("rail") is not None:
            forge = bool(rec["rail"])
    if forge is False and "forge" in roles:
        roles.remove("forge")
    decided = any(r in ("heart", "hand") or r.startswith("rented") for r in roles)
    if not decided and "dev" not in roles and rec.get("pin") and "pi" in rec.get("harnesses", []):
        roles.insert(0, "dev")
    if forge and "forge" not in roles:
        roles.append("forge")
    return roles


def derive(name, verdict, rec, fleet, models_doc, today, min_vram):
    row = fleet["hosts"][name]
    seats = models_doc.setdefault("seats", {})
    if verdict == "dark":
        if row.get("state") != "dark":
            row["state"], row["dark_since"] = "dark", today
        row.setdefault("dark_since", today)
        if name in seats:
            seats[name]["dark"] = True
        return
    row["state"], row["measured"] = "up", True
    row.pop("dark_since", None)
    roles = roles_from(row, rec, min_vram)
    if roles:
        row["roles"] = roles
    else:
        say(f"{name}: measurement leaves it no role; roles left as they were")
    gpus = None if "gpus" in rec["unread"] else rec.get("gpus", [])
    rail = rec.get("rail")
    if gpus is None:
        say(f"{name}: gpu unread (no working nvidia-smi); left as it was")
    else:
        row["gpu"] = gpus
    if rail is None:
        say(f"{name}: rail unread (none answered, or it refused the key); its models left as they were")
    if name not in seats and not (gpus or rail):
        return
    seat = seats.setdefault(name, {})
    seat.pop("dark", None)
    if gpus:
        seat["gpu"] = " + ".join(f"{g['name']} {round(g['vram_mib'] / 1024)} GiB" for g in gpus)
    if rail is not None:
        old = seat.get("models") or {}
        seat["models"] = {m: old.get(m, {}) for m in rail}
        if "serves" in seat:
            seat["serves"] = bool(rail)


def render(doc, original):
    second = original.split("\n", 2)[1] if "\n" in original else "  "
    indent = len(second) - len(second.lstrip(" ")) or 2
    return json.dumps(doc, indent=indent, ensure_ascii=original.isascii()) + "\n"


def main():
    ap = argparse.ArgumentParser(prog="registry-check.sh derive", description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--home", required=True, help=argparse.SUPPRESS)
    ap.add_argument("--root", required=True, help=argparse.SUPPRESS)
    ap.add_argument("--write", action="store_true")
    ap.add_argument("--only", default="")
    args = ap.parse_args()

    paths = [os.path.join(args.home, f) for f in FILES]
    texts = [open(p, encoding="utf-8").read() for p in paths]
    docs = [json.loads(t) for t in texts]
    fleet, models_doc = docs
    before = copy.deepcopy(docs)

    here = os.environ.get("YMIR_HOST") or os.uname().nodename.split(".")[0].lower()
    only = [s for s in args.only.split(",") if s]
    unknown = [s for s in only if s not in fleet["hosts"]]
    if unknown:
        say("not in the registry: " + ", ".join(unknown))
        return 2
    key = rail_key(args.root, models_doc)
    ssh = ssh_command(args.root)
    store = store_dir(args.root)
    today = datetime.date.today().isoformat()
    min_vram = int(os.environ.get("YMIR_FORGE_MIN_VRAM_MIB", "8192"))

    for name, row in fleet["hosts"].items():
        if only and name not in only:
            continue
        if name != here and not roads(name, row):
            say(f"{name}: the row names no road; left as it was")
            continue
        env = {"YMIR_SEAT": name, "LLAMA_SWAP_API_KEY": key}
        if os.environ.get("YMIR_RAIL_PORTS"):
            env["YMIR_RAIL_PORTS"] = os.environ["YMIR_RAIL_PORTS"]
        verdict, rec = ask(args.root, name, row, env, ssh, here)
        say(f"{name}: {verdict.replace('unread:', 'unread — ')}")
        if verdict.startswith("unread:"):
            continue
        if rec and store:
            os.makedirs(store, exist_ok=True)
            with open(os.path.join(store, name + ".json"), "w") as fh:
                json.dump(rec, fh, indent=2)
                fh.write("\n")
        derive(name, verdict, rec, fleet, models_doc, today, min_vram)

    if models_doc != before[1]:
        models_doc["updated"] = today
    for rel, path, text, doc, old in zip(FILES, paths, texts, docs, before):
        if doc == old:
            continue
        new = render(doc, text)
        sys.stdout.writelines(difflib.unified_diff(text.splitlines(True), new.splitlines(True),
                                                   "a/" + rel, "b/" + rel))
        if args.write:
            with open(path + ".tmp", "w", encoding="utf-8") as fh:
                fh.write(new)
            os.replace(path + ".tmp", path)
            say(f"wrote {rel} — the operator commits it")
    return 0


if __name__ == "__main__":
    sys.exit(main())
