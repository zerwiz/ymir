"""`ymir registry` — where is X, who runs it, is it up: one generated index (plan 312).

    ymir registry                    the seats asked, and how many rows of each kind
    ymir registry <kind>             every machine · errand · agent · repo · plan · door · team · feature
    ymir registry <words>            every row that holds the words, in any kind
    ymir registry <kind> <words>     the same, in one kind
    ymir registry --json …           the same answer for a program
    ymir registry write              ask every seat and write the index (the heart's timer runs this)
    ymir registry serve              the read-only API over the index, on loopback

The index is GENERATED from records that already exist and is never edited by hand:

    machine   the fleet registry (fleet.json) and each machine's capability record
    errand    every seat's state/*.meta, matched against its herdr panes
    agent     herdr panes no errand record claims
    repo      identity/projects.yaml, checked against the clones each seat really holds
    plan      the plan ledger, as bin/records/plans_state.py reads it
    door      the token ward's record doors, identity/services.yaml (services, tunnels) and the
              desk's switch marks: a thing switched off is `off`, never `down` (plan 404)
    team      data/teams.yaml
    feature   the feature catalogue, keyed by catalogue entry ID (NN-NNN)

`up` says what was MEASURED: a seat that did not answer makes its rows `unknown`, never `down`.

Written to <state>/registry/index.json on the heart. Another seat reads it over the heart's API with
its door token; when the heart cannot be asked, a local index is used and the answer says so.

Env: YMIR_REGISTRY_URL · YMIR_REGISTRY_PORT · YMIR_REGISTRY_TIMEOUT (seconds a seat may take, 60)
"""
from __future__ import annotations

import base64
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from ymir import doctor, proc
from ymir.errors import YmirError
from ymir.resolve import RECORD_DOORS, Resolver

VERSION = 1
KINDS = ("machine", "errand", "agent", "repo", "plan", "door", "team", "feature")
COLUMNS = ("kind", "id", "where", "who", "up", "detail")
STALE_AFTER = 30 * 60
FINISHED = re.compile(r"^(done|failed|false-done|unproven|reaped|closed|stopped)\b", re.IGNORECASE)


def row(kind: str, ident: str, *, name: str = "", where: str = "", who: str = "", up: str = "unknown",
        detail: str = "", **extra) -> dict:
    return {"kind": kind, "id": ident, "name": name or ident, "where": where, "who": who, "up": up,
            "detail": detail, **extra}


# ── reading the records ──────────────────────────────────────────────────────
def _yaml(path: Path, problems: list[str]) -> dict:
    try:
        import yaml
    except ImportError as error:
        raise YmirError("the registry needs PyYAML: run it with `uv run`, or install python3-yaml.") from error
    try:
        data = yaml.safe_load(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        problems.append(f"{path} is not there")
        return {}
    except (OSError, yaml.YAMLError) as error:
        problems.append(f"{path} cannot be read: {' '.join(str(error).split())[:200]}")
        return {}
    return data if isinstance(data, dict) else {}


def _rows_of(data: dict, key: str) -> list[dict]:
    value = data.get(key)
    return [item for item in value if isinstance(item, dict)] if isinstance(value, list) else []


# ── asking the seats ─────────────────────────────────────────────────────────
def _timeout(r: Resolver) -> float:
    try:
        return float(r.env.get("YMIR_REGISTRY_TIMEOUT") or 60)
    except ValueError:
        return 60.0


def ask_seat(r: Resolver, host: str, repo_paths: list[str]) -> dict:
    """The facts of one seat, or {"error": why}. This seat is asked directly, others over ssh."""
    script = Path(__file__).with_name("seat_facts.py")
    arg = base64.b64encode(json.dumps({"repo_paths": repo_paths}).encode()).decode()
    fleet = r.fleet()
    if host == fleet.hostname:
        done = proc.run([sys.executable, "-I", str(script), arg], env=r.env, timeout=_timeout(r))
    else:
        target = fleet.ssh_target(host)
        if not target:
            return {"error": "no ssh road: fleet.json holds no tailnet name and user for it", "asked": False}
        done = proc.run(
            ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", target, "python3", "-I", "-", arg],
            env=r.env, timeout=_timeout(r), input=script.read_text(encoding="utf-8"),
        )
    if done.code != 0:
        why = (done.err.strip().splitlines() or [f"exit {done.code}"])[-1]
        return {"error": why[:200], "asked": True}
    try:
        return json.loads(done.out)
    except ValueError:
        return {"error": "its answer was not JSON", "asked": True}


def gather(r: Resolver, repo_paths: list[str]) -> dict[str, dict]:
    """Every machine in the fleet registry (and this one), asked at once. A phone is not asked."""
    fleet = r.fleet()
    hosts = {name for name, spec in fleet.hosts.items() if set(spec.get("roles") or []) - {"hand"}}
    hosts.add(fleet.hostname)
    with ThreadPoolExecutor(max_workers=8) as pool:
        asked = {host: pool.submit(ask_seat, r, host, repo_paths) for host in sorted(hosts)}
        return {host: future.result() for host, future in asked.items()}


# ── one builder per kind ─────────────────────────────────────────────────────
def _answered(facts: dict) -> bool:
    return bool(facts) and "error" not in facts


def _seat_up(seats: dict[str, dict], host: str) -> str:
    facts = seats.get(host)
    if facts is None:
        return "unknown"
    if _answered(facts):
        return "up"
    return "down" if facts.get("asked") else "unknown"


def machines(r: Resolver, seats: dict[str, dict]) -> list[dict]:
    fleet = r.fleet()
    newest: dict[str, dict] = {}
    for facts in seats.values():
        for record in facts.get("capability") or []:
            if record.get("at", 0) >= newest.get(record["host"], {}).get("at", 0):
                newest[record["host"]] = record
    out = []
    for host in sorted(set(fleet.hosts) | set(seats)):
        spec, facts, cap = fleet.hosts.get(host, {}), seats.get(host, {}), newest.get(host)
        roles = list(spec.get("roles") or (cap or {}).get("roles") or [])
        parts = []
        if cap:
            vram = " + ".join(f"{g.get('name')} {g.get('vram_mib')}MiB" for g in cap.get("gpus") or [])
            parts.append(vram or ("gpu unread" if "gpus" in (cap.get("unread") or []) else "no gpu"))
            parts.append("harnesses " + (" ".join(cap.get("harnesses") or []) or "none"))
            parts.append(f"{len(cap.get('models') or [])} models")
            parts.append(f"{cap.get('disk_free_gib')}GiB free")
            parts.append(f"measured {max(0, int(time.time()) - cap.get('at', 0)) // 3600}h ago")
        else:
            parts.append("no capability record (bin/fleet/machine-record.sh write)")
        if facts.get("pin"):
            parts.append(f"pin {facts['pin']}")
        if facts.get("error"):
            parts.append(facts["error"])
        out.append(row("machine", host, where=host, who=" ".join(roles), up=_seat_up(seats, host),
                       detail=" · ".join(parts), roles=roles, capability=cap,
                       services=list(spec.get("services") or []), heart=host == fleet.heart))
    return out


def _pane_of(errand: dict, panes: list[dict]) -> dict | None:
    """The live pane of an errand. Pane ids are reused, so the id alone proves nothing."""
    for pane in panes:
        same_work = errand["worktree"] and pane["cwd"] == errand["worktree"]
        if pane["name"] == errand["id"] or (pane["pane"] == errand["window"] and same_work):
            return pane
    return None


def errands_and_agents(seats: dict[str, dict]) -> list[dict]:
    out = []
    for host, facts in sorted(seats.items()):
        panes = facts.get("agents")
        claimed = set()
        for errand in facts.get("errands") or []:
            pane = _pane_of(errand, panes or [])
            finished = (errand["done_mark"] or errand["seat_state"] == "done"
                        or bool(FINISHED.match(errand["status"])))
            if pane:
                claimed.add(pane["pane"])
                up = "done" if finished and pane["status"] != "working" else "up"
            elif finished:
                up = "done"
            else:
                up = "unknown" if panes is None else "gone"
            where = f"{host}:{pane['pane']}" if pane else f"{host}:{errand['worktree'] or errand['project']}"
            who = " ".join(filter(None, (errand["harness"], errand["model"])))
            detail = " · ".join(filter(None, (
                pane["status"] if pane else "", errand["launch_iso"],
                f"for {errand['sender']}" if errand["sender"] else "", errand["status"][:100])))
            out.append(row("errand", errand["id"], where=where, who=who, up=up, detail=detail, machine=host,
                           worktree=errand["worktree"], sender=errand["sender"]))
        for pane in panes or []:
            if pane["pane"] not in claimed:
                out.append(row("agent", f"{host}:{pane['pane']}", name=pane["name"] or pane["title"],
                               where=f"{host}:{pane['cwd']}", who=pane["agent"], up="up",
                               detail=" · ".join(filter(None, (pane["status"], pane["title"]))), machine=host))
    order = {"up": 0, "gone": 1, "unknown": 2, "done": 3}
    return sorted(out, key=lambda x: (x["kind"], order.get(x["up"], 9), x["id"]))


def _slug(remote: str) -> str:
    """owner/repo of a remote URL, for matching a clone to its registry row."""
    parts = [p for p in re.split(r"[/:]", remote.strip().removesuffix(".git").rstrip("/")) if p]
    return "/".join(parts[-2:]).lower()


def repos(projects: list[dict], seats: dict[str, dict]) -> list[dict]:
    held = {host: {c["path"]: c for c in facts.get("clones") or []} for host, facts in seats.items()}
    claimed: set[tuple[str, str]] = set()
    out = []
    for project in projects:
        ident = str(project.get("id") or "")
        git = project.get("git") if isinstance(project.get("git"), dict) else {}
        slug = f"{git.get('owner')}/{git.get('repo')}".lower() if git.get("owner") and git.get("repo") else ""
        declared = project.get("clones") if isinstance(project.get("clones"), dict) else {}
        found, missing, unasked = [], [], []
        for host, path in declared.items():
            if not _answered(seats.get(host, {})):
                unasked.append(f"{host}:{path}")
            elif str(path) in held[host]:
                claimed.add((host, str(path)))
                found.append((host, held[host][str(path)]))
            else:
                missing.append(f"{host}:{path}")
        for host, by_path in held.items():
            for path, clone in by_path.items():
                if slug and _slug(clone["origin"]) == slug and (host, path) not in claimed:
                    claimed.add((host, path))
                    found.append((host, clone))
        up = "up" if found and not missing else "missing" if missing else "unknown"
        detail = [slug] if slug else []
        detail += [f"{c['branch']} on {h}, {c['worktrees']} worktrees" for h, c in found]
        detail += [f"declared but not there: {m}" for m in missing]
        detail += [f"not checked: {u}" for u in unasked]
        out.append(row("repo", ident, name=str(project.get("name") or ident),
                       where=" ".join(f"{h}:{c['path']}" for h, c in found) or " ".join(unasked + missing),
                       who=" ".join(filter(None, (str(project.get("company") or ""),
                                                  str(project.get("delivery") or "")))),
                       up=up, detail=" · ".join(detail), registered=True))
    for host, by_path in sorted(held.items()):
        for path, clone in sorted(by_path.items()):
            if (host, path) not in claimed:
                out.append(row("repo", f"unregistered:{host}:{Path(path).name}", name=Path(path).name,
                               where=f"{host}:{path}", up="up",
                               detail=f"no row in projects.yaml · {_slug(clone['origin']) or 'no origin'}",
                               registered=False))
    return out


def plans(r: Resolver, problems: list[str]) -> list[dict]:
    reader = r.root() / "bin" / "records" / "plans_state.py"
    done = proc.run([sys.executable, str(reader), "--json", "--home", str(r.home())], env=r.env,
                    timeout=_timeout(r))
    try:
        state = json.loads(done.out) if done.code == 0 else None
    except ValueError:
        state = None
    if state is None:
        problems.append(f"the plan ledger could not be read ({(done.err.strip().splitlines() or ['?'])[-1][:200]})")
        return []
    home = str(r.home()) + os.sep
    return [row("plan", f"{p.get('project')}/{p.get('slug')}", name=str(p.get("title") or p.get("slug")),
                where=str(p.get("path", "")).removeprefix(home),
                who=str(p.get("owner_name") or p.get("owner") or ""), up=str(p.get("state") or "open"),
                detail=str(p.get("title") or ""), number=str(p.get("number") or ""))
            for p in state.get("plans", [])]


def _listens(seats: dict[str, dict], host: str, ports: list[int]) -> str:
    facts = seats.get(host, {})
    heard = facts.get("listening")
    if not ports or not _answered(facts) or heard is None:
        return "unknown"
    return "up" if all(p in heard for p in ports) else "down"


def _said(value) -> str:
    """A registry field as words: a list is joined, `none` and an absent field say nothing."""
    values = value if isinstance(value, list) else [value]
    return " ".join(str(v) for v in values if v and str(v) != "none")


def doors(r: Resolver, services: dict, desk: list[dict], seats: dict[str, dict]) -> list[dict]:
    fleet = r.fleet()
    heart = fleet.heart or fleet.hostname
    out = []
    for name, port_name in {**RECORD_DOORS, "a2a": "a2a_directory", "registry": "registry"}.items():
        port = r.port(port_name)
        out.append(row("door", f"record:{name}", where=f"{heart}:{port}", who="door-ward (token)",
                       up=_listens(seats, heart, [port]), detail="record door on the heart's loopback",
                       ports=[port]))
    default_host = str(services.get("host") or heart)
    marks = set(seats.get(heart, {}).get("switched_off") or [])  # the desk runs on the heart
    off_hosts = {urllib.parse.urlsplit(str(s.get("url"))).hostname
                 for s in desk if s.get("name") in marks and s.get("url")}
    for service in _rows_of(services, "services"):
        ident = str(service.get("id") or "")
        host = str(service.get("host") or default_host).split()[0]
        ports = [p for p in service.get("ports") or [] if isinstance(p, int)]
        url = str(service.get("public_url") or "")
        off = ident in marks or (url and urllib.parse.urlsplit(url).hostname in off_hosts)
        raised = _said(service.get("unit")) or _said(service.get("compose"))
        script = _said(service.get("script"))
        detail = " · ".join(filter(None, (
            f"raised by {raised}" if raised else "", f"runs {script}" if script else "",
            f"dir {_said(service.get('dir'))}" if _said(service.get("dir")) else "", url,
            f"runbook {service['runbook']}" if service.get("runbook") else "",
            f"criticality {service.get('criticality') or 'unset'}",
            "switched off at the desk" if off else "")))
        out.append(row("door", f"service:{ident}", name=str(service.get("name") or ident),
                       where=host + (":" + ",".join(map(str, ports)) if ports else ""),
                       who=str(service.get("owner") or ""), up="off" if off else _listens(seats, host, ports),
                       detail=detail, ports=ports, public_url=url))
    for tunnel in _rows_of(services, "tunnels"):
        ident = str(tunnel.get("tunnel") or "")
        host = str(tunnel.get("host") or default_host).split()[0]
        names = [str(n) for n in tunnel.get("hostnames") or []]
        facts = seats.get(host, {})
        running = facts.get("tunnels")
        config = os.path.basename(str(tunnel.get("config") or ""))
        if names and all(n in off_hosts for n in names):
            up = "off"
        elif not _answered(facts) or running is None:
            up = "unknown"
        else:
            up = "up" if config in running else "down"
        out.append(row("door", f"tunnel:{ident}", where=host, who="cloudflared", up=up,
                       detail=" ".join(names) + (" · switched off at the desk" if up == "off" else ""),
                       hostnames=names))
    return out


def teams(data: dict, seats: dict[str, dict]) -> list[dict]:
    out = []
    for team in _rows_of(data, "teams"):
        lead = team.get("orchestrator") if isinstance(team.get("orchestrator"), dict) else {}
        where = [str(s) for s in team.get("seats") or []]
        members = [str(m.get("figure")) for m in team.get("members") or [] if isinstance(m, dict)]
        out.append(row("team", str(team.get("id") or ""), name=str(team.get("name") or ""), where=" ".join(where),
                       who=f"{lead.get('figure', '?')} on {lead.get('seat', '?')}",
                       up=_seat_up(seats, str(lead.get("seat") or "")),
                       detail=f"{team.get('name', '')} · members {' '.join(members) or 'none'} · "
                              f"projects {' '.join(map(str, team.get('projects') or [])) or 'none'}",
                       seats=where, members=members))
    return out


def features(root: Path) -> list[dict]:
    """The catalogue by entry ID. A number two entries share is spelled with the whole file stem.
    A fragment that holds no feature row (a table's heading, a blank) is not listed."""
    entries = sorted((root / "docs" / "features" / "_catalogue" / "entries").glob("*.md"))
    numbers = [m.group(0) if (m := re.match(r"\d\d-\d{3}", e.stem)) else e.stem for e in entries]
    out = []
    for entry, number in zip(entries, numbers):
        text = entry.read_text(encoding="utf-8", errors="replace")
        section = re.search(r"^section:\s*(\S+)", text, re.MULTILINE)
        table = next((line for line in text.splitlines() if line.startswith("|")), "")
        cells = [c.strip() for c in table.strip("|").split("|")]
        name = re.sub(r"[*`\[\]]|\([^)]*\)", "", cells[1]).strip() if len(cells) > 1 else ""
        page = re.search(r"\]\((docs/[^)]+)\)", table)
        if not name.strip("- ") or name == "Feature":
            continue
        ident = number if numbers.count(number) == 1 else entry.stem
        out.append(row("feature", ident, name=name, who=section.group(1) if section else "",
                       where=page.group(1) if page else str(entry.relative_to(root)), up="listed",
                       detail=name, entry=entry.stem))
    return out


# ── the index ────────────────────────────────────────────────────────────────
def build(r: Resolver, seats: dict[str, dict] | None = None) -> dict:
    problems: list[str] = []
    projects = _rows_of(_yaml(r.hoard() / "identity" / "projects.yaml", problems), "projects")
    services = _yaml(r.hoard() / "identity" / "services.yaml", problems)
    desk_file = r.settings_dir() / "gimle" / "services.yaml"
    desk = _rows_of(_yaml(desk_file, problems), "services") if desk_file.is_file() else []
    team_data = _yaml(r.data_dir() / "teams.yaml", problems)
    if seats is None:
        paths = sorted({str(path) for p in projects if isinstance(p.get("clones"), dict)
                        for path in p["clones"].values()})
        seats = gather(r, paths)
    rows = [*machines(r, seats), *errands_and_agents(seats), *repos(projects, seats), *plans(r, problems),
            *doors(r, services, desk, seats), *teams(team_data, seats), *features(r.root())]
    return {
        "version": VERSION, "generated_at": int(time.time()), "generated_on": r.fleet().hostname,
        "seats": {h: {"answered": _answered(f), "error": f.get("error", "")} for h, f in seats.items()},
        "problems": problems, "rows": rows,
    }


def index_path(r: Resolver) -> Path:
    return r.state_dir() / "registry" / "index.json"


def write(r: Resolver) -> tuple[Path, dict]:
    index = build(r)
    path = index_path(r)
    path.parent.mkdir(parents=True, exist_ok=True)
    partial = path.with_suffix(f".{os.getpid()}.tmp")
    partial.write_text(json.dumps(index, default=str) + "\n", encoding="utf-8")
    partial.chmod(0o600)
    os.replace(partial, path)
    return path, index


def _local(r: Resolver) -> dict | None:
    path = index_path(r)
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return None
    except (OSError, ValueError) as error:
        raise YmirError(f"{path} cannot be read ({error}). Write it again: ymir registry write.") from error


def load(r: Resolver) -> tuple[dict, str]:
    """(the index, a note when it is not the heart's own). The heart reads its file; others ask it."""
    fleet = r.fleet()
    why = ""
    if r.env.get("YMIR_REGISTRY_URL") or (fleet.heart and not fleet.is_heart):
        url = r.registry_url() + "/registry"
        try:
            request, why = doctor._request(r, url)
            with doctor._OPENER.open(request, timeout=10) as answer:
                return json.load(answer), ""
        except (urllib.error.URLError, OSError, ValueError) as error:
            why = f"the heart's registry did not answer ({getattr(error, 'reason', error)}){why}"
    index = _local(r)
    if index is None:
        raise YmirError((why + ". " if why else "") + "No index here yet. Write one: ymir registry write.")
    return index, f"{why}; this is the index written on this seat" if why else ""


# ── asking it ────────────────────────────────────────────────────────────────
def kind_of(word: str) -> str:
    word = word.lower()
    return next((k for k in KINDS if word in (k, k + "s")), "")


def select(index: dict, kind: str = "", words: str = "") -> list[dict]:
    """Rows of a kind that hold every word. An exact id wins over every partial match."""
    rows = [x for x in index.get("rows", []) if not kind or x["kind"] == kind]
    wanted = words.lower().split()
    if not wanted:
        return rows
    exact = [x for x in rows if words.lower() in (x["id"].lower(), x["id"].lower().split(":", 1)[-1])]
    if exact:
        return exact
    return [x for x in rows
            if all(w in " ".join(str(x[c]) for c in (*COLUMNS, "name")).lower() for w in wanted)]


def _clip(text: str, width: int) -> str:
    text = " ".join(str(text).split())
    return text if len(text) <= width else text[: width - 1] + "…"


def table(rows: list[dict], *, full: bool = False) -> str:
    """A plain table for a person. A few rows are shown whole, one field a line."""
    if full:
        return "\n\n".join("\n".join(f"{c:<7} {x[c]}" for c in COLUMNS if x[c]) for x in rows)
    widths = {"kind": 7, "id": 40, "where": 44, "who": 30, "up": 8, "detail": 70}
    cells = [[_clip(x[c], widths[c]) for c in COLUMNS] for x in rows]
    size = [max([len(c)] + [len(line[i]) for line in cells]) for i, c in enumerate(COLUMNS)]
    lines = [[c.upper() for c in COLUMNS], *cells]
    return "\n".join("  ".join(v.ljust(size[i]) for i, v in enumerate(line)).rstrip() for line in lines)


def header(index: dict, note: str = "") -> str:
    age = max(0, int(time.time()) - index.get("generated_at", 0))
    seats = index.get("seats", {})
    answered = sorted(h for h, s in seats.items() if s.get("answered"))
    lines = [f"registry written on {index.get('generated_on')} {age // 60} min ago · "
             f"{len(answered)} of {len(seats)} seats answered: {' '.join(answered) or 'none'}"]
    if age > STALE_AFTER:
        lines.append("STALE: older than 30 min (on the heart: systemctl --user status registry-write.timer)")
    if note:
        lines.append(f"NOTE: {note}")
    lines += [f"PROBLEM: {p}" for p in index.get("problems", [])]
    return "\n".join(lines)


def overview(index: dict) -> str:
    lines = [f"{'KIND':<8} {'ROWS':>5}  BY STATE"]
    for kind in KINDS:
        rows = select(index, kind)
        states: dict[str, int] = {}
        for x in rows:
            states[x["up"]] = states.get(x["up"], 0) + 1
        lines.append(f"{kind:<8} {len(rows):>5}  " + " · ".join(f"{n} {s}" for s, n in sorted(states.items())))
    return "\n".join(lines)
