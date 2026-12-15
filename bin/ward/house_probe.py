#!/usr/bin/env python3
"""house_probe.py — measure the disk and the containers, and say what is wrong (plan 337).

  house_probe.py [--only disk|containers] [--json]

One probe, three readers: the hound (findings), housewatch (two rows), Eir and the Nornir
(house-mend.py). It only reads. It never reads a container's environment, because that is
where keys live: `docker inspect` is asked for the named fields and nothing else.

Lines are settings (RULES/07): `house:` in the home's config/guardian.yaml.
What cannot be measured (no docker, no btrfs right) is left out and named on stderr, never
reported as healthy by a zero.

Exit: 0 nothing found · 1 findings · 2 usage.
"""
# card:
#   id: house-probe
#   does: measure the disk (df and btrfs allocation) and the containers (unhealthy, broken DNS, stray, duplicate, error loop) and print findings
#   when: the disk is filling; a container misbehaves or nobody knows who raised it
#   run: bin/ward/house_probe.py [--only disk|containers] [--json]
#   effect: read
#   test: bin/ward/tests/test_house_probe.sh
#   reason: box-ledger keeps memory and CPU over time; it judges neither the disk nor a container's health, DNS or owner (plan 337)
# end card
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "garmr"))
import common  # noqa: E402
import rules  # noqa: E402

GIB = 1024 ** 3
INSPECT = ('{"name":{{json .Name}},"status":{{json .State.Status}},'
           '"health":{{if .State.Health}}{{json .State.Health.Status}}{{else}}""{{end}},'
           '"labels":{{json .Config.Labels}},"image":{{json .Config.Image}},'
           '"network":{{json .HostConfig.NetworkMode}},"finished":{{json .State.FinishedAt}}}')
ERROR_LINE = re.compile(r"error|fail|refused|misconf|exception|panic|denied", re.I)


def settings() -> dict:
    return common.load_config()["house"]


def docker(args: list[str], timeout: int = 20) -> tuple[int, str]:
    exe = os.environ.get("YMIR_DOCKER") or shutil.which("docker")
    if not exe:
        return 127, ""
    try:
        r = subprocess.run([exe, *args], capture_output=True, text=True, errors="replace", timeout=timeout)
    except (OSError, subprocess.TimeoutExpired):
        return 124, ""
    # `docker logs` writes the container's stderr to ours; both are the container's log
    return r.returncode, r.stdout + (r.stderr if args[:1] == ["logs"] else "")


def note(text: str) -> None:
    print(f"house-probe: unmeasured — {text}", file=sys.stderr)


# ── the disk ──────────────────────────────────────────────────────────────────
def free_gib() -> float:
    if os.environ.get("HOUSE_PROBE_FREE_GIB"):
        return float(os.environ["HOUSE_PROBE_FREE_GIB"])
    st = os.statvfs(os.environ.get("HOUSE_PROBE_ROOT", "/"))
    return st.f_bavail * st.f_frsize / GIB


def btrfs_usage() -> str | None:
    """The text of `btrfs filesystem usage -b`, or None where it does not apply."""
    fixture = os.environ.get("HOUSE_PROBE_BTRFS_FILE")
    if fixture is not None:
        with open(fixture or os.devnull) as handle:
            return handle.read() or None
    if not shutil.which("btrfs"):
        return None
    r = subprocess.run(["btrfs", "filesystem", "usage", "-b", os.environ.get("HOUSE_PROBE_ROOT", "/")],
                       capture_output=True, text=True, timeout=30)
    return r.stdout if r.returncode == 0 else None


def disk_findings(cfg: dict) -> list[dict]:
    out: list[dict] = []
    free = free_gib()
    level = "stop" if free < cfg["stop_free_gib"] else "warn" if free < cfg["warn_free_gib"] else ""
    if level:
        out.append({"kind": "disk_low", "target": "/", "level": level,
                    "detail": f"{free:.0f} GiB free (line {cfg[level + '_free_gib']})"})
    text = btrfs_usage()
    if text:
        unalloc = re.search(r"Device unallocated:\s+(\d+)", text)
        meta = re.search(r"^Metadata,[^:]*:\s*Size:(\d+), Used:(\d+)", text, re.M)
        why = []
        if unalloc and int(unalloc.group(1)) < cfg["alloc_min_gib"] * GIB:
            why.append(f"{int(unalloc.group(1)) / GIB:.1f} GiB unallocated")
        if meta and int(meta.group(1)):
            pct = 100 * int(meta.group(2)) / int(meta.group(1))
            # nearly full metadata only bites when btrfs cannot allocate another chunk
            if pct > cfg["metadata_max_pct"]:
                why.append(f"metadata {pct:.0f}% used")
        if why:
            out.append({"kind": "disk_alloc", "target": "/", "detail": ", ".join(why)})
    return out


# ── the containers ────────────────────────────────────────────────────────────
def list_containers() -> list[dict] | None:
    rc, ids = docker(["ps", "-aq"])
    if rc != 0:
        note("docker did not answer")
        return None
    if not ids.split():
        return []
    rc, text = docker(["inspect", "--format", INSPECT, *ids.split()], timeout=60)
    rows = []
    for line in text.splitlines():
        try:
            row = json.loads(line)
        except ValueError:
            continue
        row["name"] = row["name"].lstrip("/")
        row["labels"] = row.get("labels") or {}
        rows.append(row)
    return rows


def owned(box: dict) -> bool:
    return bool(box["labels"].get("com.docker.compose.project") or box["labels"].get("ymir.owner"))


def _is_stray(folder: str) -> bool:
    return "/.yggdrasil/" in folder or folder.startswith("/tmp/") or "scratchpad" in folder


def _family(image: str) -> str:
    name = image.split("@")[0]
    if ":" in name.rsplit("/", 1)[-1]:
        name = name.rsplit(":", 1)[0]
    return name.rsplit("/", 1)[-1]


def dns_broken(box: dict) -> bool:
    """A container on a user network whose resolver is not Docker's cannot find its siblings."""
    if box["network"] in ("default", "bridge", "host", "none", "") or box["network"].startswith("container:"):
        return False
    rc, text = docker(["exec", box["name"], "cat", "/etc/resolv.conf"])
    if rc != 0 or "nameserver" not in text:
        return False  # no cat in the image: unmeasured, never a finding
    return "127.0.0.11" not in text


# a scheduler saying it ran its job is not an error loop, whatever words the job's name holds (plan 430)
ROUTINE_LINE = re.compile(r"\b(cron|crond|pg_cron)\b.{0,60}\b(LOG|INFO|NOTICE|CMD|starting|succeeded|completed)\b", re.IGNORECASE)


def error_loop(box: dict, floor: int) -> str:
    rc, text = docker(["logs", "--since", "5m", "--tail", "2000", box["name"]], timeout=30)
    if rc != 0:
        return ""
    seen: dict[str, int] = {}
    for line in text.splitlines():
        if ERROR_LINE.search(line) and not ROUTINE_LINE.search(line):
            key = re.sub(r"\d+", "#", line).strip()[-160:]
            seen[key] = seen.get(key, 0) + 1
    worst = max(seen.items(), key=lambda kv: kv[1], default=("", 0))
    return f"{worst[1]}x in 5 min: {worst[0]}" if worst[1] >= floor else ""


def container_findings(cfg: dict) -> list[dict]:
    boxes = list_containers()
    if boxes is None:
        return []
    out: list[dict] = []

    def add(kind: str, box: dict, detail: str) -> None:
        out.append({"kind": kind, "target": box["name"], "detail": detail, "owned": owned(box)})

    families: dict[str, dict[str, str]] = {}  # image family -> {container: its stack}
    for box in boxes:
        folder = box["labels"].get("com.docker.compose.project.working_dir", "")
        if folder and _is_stray(folder):
            add("container_stray", box, "raised from a worktree or scratch folder")
        if box["status"] != "running":
            continue
        families.setdefault(_family(box["image"]), {})[box["name"]] = (
            box["labels"].get("com.docker.compose.project") or box["name"])
        if not owned(box):
            add("container_unowned", box, "no compose project and no ymir.owner label")
        if box["health"] == "unhealthy":
            add("container_unhealthy", box, "reports unhealthy")
        if dns_broken(box):
            add("container_dns", box, "uses the host resolver, not Docker's")
        loop = error_loop(box, cfg["error_loop_min"])
        if loop:
            add("container_error_loop", box, loop)
    for family, names in sorted(families.items()):
        if len(set(names.values())) > 1:  # one stack running an image twice is its own design
            out.append({"kind": "container_duplicate", "target": family,
                        "detail": ", ".join(sorted(names)), "owned": False})
    piled = [b for b in boxes if b["status"] in ("exited", "dead")]
    if len(piled) > cfg["dead_pile_max"]:
        out.append({"kind": "container_dead_pile", "target": "containers",
                    "detail": f"{len(piled)} stopped or dead", "owned": False})
    return out


def probe(only: str = "") -> list[dict]:
    cfg = settings()
    rows = [] if only == "containers" else disk_findings(cfg)
    rows += [] if only == "disk" else container_findings(cfg)
    loaded = common.load_config()
    for row in rows:
        row["sense"] = "house"
        row["severity"] = rules.evaluate(row, loaded)["severity"]
    return rows


def main(argv: list[str]) -> int:
    only, as_json = "", False
    args = list(argv)
    while args:
        arg = args.pop(0)
        if arg == "--json":
            as_json = True
        elif arg == "--only" and args and args[0] in ("disk", "containers"):
            only = args.pop(0)
        elif arg in ("-h", "--help"):
            print(__doc__)
            return 0
        else:
            print(f"house-probe: unknown argument {arg}\nhelp: house_probe.py [--only disk|containers] [--json]",
                  file=sys.stderr)
            return 2
    rows = probe(only)
    if as_json:
        print(json.dumps(rows))
    else:
        print(f"findings[{len(rows)}]{{kind,severity,target,detail}}:")
        for row in rows:
            print('  "%s","%s","%s","%s"' % (row["kind"], row["severity"], row["target"],
                                            row["detail"].replace('"', "'")))
    return 1 if rows else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
