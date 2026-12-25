#!/usr/bin/env python3
"""mcp-config-seat.py — seat ONE MCP server set into every harness on this host.

The law (the Allfather, 2026-11-10): *engram is Völundr's engine only.* Every harness —
pi, opencode, claude, cursor, codex, hermes — reaches memory through the WELL DOOR
(this body's gateway, ``http://127.0.0.1:<port>/mcp/well``), never through a direct
``engram-mcp --db <store>`` stdio server. A direct server writes into the seat's own
file, bypasses the gateway journal, and never reaches the heart.

And the widening, same day: every harness carries the SAME set as pi's
``~/.pi/agent/mcp-adapter.json`` (minus engram), generated from that one source in
each harness's own format — never a second hand-kept list per harness.

What it does, per harness present on this host (a harness that is absent is a clean
skip, RULES/25):

  * pi       rewrites ``mcp-adapter.json`` + ``mcp.json`` (the two names pi and Ymir read)
             with the direct engram dropped and the record doors on the gateway
  * opencode ``~/.config/opencode/opencode.json`` and the repo's ``opencode.json``, ``mcp{}``
  * claude   user scope, through ``claude mcp add-json/remove --scope user`` — never by
             editing ``~/.claude.json`` behind the CLI's back
  * cursor   ``~/.cursor/mcp.json``
  * codex    ``~/.codex/config.toml``, inside ONE marked block this door owns
  * hermes   prunes the direct engram from ``~/.hermes/config.yaml``; the adds are
             ``bin/seat/hermes-seat.sh``'s, which mirrors the same pi source

Out of the set for every harness, pi included: the direct engram, and the retired names
``gmail``, ``drive``, ``docs`` (the Allfather, 2026-11-10; ``YMIR_MCP_RETIRED`` replaces the list).
They are removed where found and never seated.

It is a NAMED merge: only the server names in the set (and the stale engram) are
touched; every other server the operator seated stays. A file it changes is backed up
first (``<file>.bak-<UTC stamp>``).

The set itself is the UNION of pi's TWO files — ``mcp-adapter.json`` (what the MCP gateway and
Ymir's tools read on a seat whose builtin MCP is off) and ``mcp.json`` (pi 1.3+'s own) — because
taking one alone left a server the operator seated in the other unreachable. Measured 2026-11-20:
``gimle`` stood in ``mcp.json`` with its url and Authorization header, ``mcp-adapter.json`` never
held it, and ``mcp({ server: "gimle" })`` answered not found.

Secrets by reference only: a server whose spec carries a literal secret (an inline
``clientSecret``, a token in ``env`` or ``headers``) is NOT copied to another harness —
it is named in the output so the operator can move it to a reference. A value that is
a reference (``$VAR``, ``${VAR}``, ``{env:VAR}``) is fine.

Usage (through the shell face):
  bin/bridge/mcp-config.sh seat            seat every harness present
  bin/bridge/mcp-config.sh seat --check    report what would change; change nothing (exit 1 if drift)
  bin/bridge/mcp-config.sh harness <name>  print the set in one harness's format (pi|opencode|claude|cursor|codex)
"""
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print('mcp-config-seat.py — seat ONE MCP server set into every harness on this host.')
    raise SystemExit(0)
import copy
import datetime as _dt
import json
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
HOME = os.path.expanduser("~")
STAMP = _dt.datetime.now(_dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
CODEX_BEGIN = "# >>> ymir mcp (bin/bridge/mcp-config.sh seat) — generated, do not hand-edit >>>"
CODEX_END = "# <<< ymir mcp <<<"
RECORD_DOORS = ("well", "bolthorn", "skuld", "snotra")
# Out of the set for EVERY harness, pi included (the Allfather, 2026-11-10): removed where found,
# never seated. YMIR_MCP_RETIRED (comma-separated) replaces the list.
RETIRED = tuple(n.strip() for n in os.environ.get("YMIR_MCP_RETIRED", "gmail,drive,docs").split(",") if n.strip())
SECRET_KEY = re.compile(r"(secret|token|passw|api[_-]?key|authorization|bearer|cookie)", re.I)
REFERENCE = re.compile(r"^\s*(\$\{?[A-Za-z_][A-Za-z0-9_]*\}?|\{env:[A-Za-z_][A-Za-z0-9_]*\})\s*$")

rows: list[tuple[str, str, str]] = []
drift = 0
# Servers that did not answer their health probe at this render (plan 459, fix 4): name → why. A seated name in
# DOWN is taken out of every harness but pi, whose files are the source and keep the operator's spec whole.
DOWN: dict[str, str] = {}
# `--dry-run` (plan 317): print the diff of every JSON a seat would write, and write nothing.
DRY_RUN = "--dry-run" in sys.argv


def say(harness: str, state: str, detail: str) -> None:
    rows.append((harness, state, detail.replace('"', "'")))


def load_json(path: str, default):
    try:
        with open(path) as fh:
            return json.load(fh)
    except Exception:
        return default


def backup(path: str) -> None:
    if os.path.exists(path):
        shutil.copy2(path, f"{path}.bak-{STAMP}")


def write_json(path: str, doc) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".seat.tmp"
    with open(tmp, "w") as fh:
        json.dump(doc, fh, indent=2)
        fh.write("\n")
    os.replace(tmp, path)


def have(cmd: str) -> bool:
    return shutil.which(cmd) is not None


# ── the one set ───────────────────────────────────────────────────────────────

def is_direct_engram(name: str, spec) -> bool:
    """A harness-facing engram: the name `engram`, or any stdio that runs engram-mcp.
    The well door (a URL on the gateway) replaces both."""
    if name == "engram":
        return True
    if not isinstance(spec, dict):
        return False
    cmd = spec.get("command")
    parts = cmd if isinstance(cmd, list) else [cmd or ""]
    parts = [str(p) for p in parts] + [str(a) for a in (spec.get("args") or [])]
    return any(os.path.basename(p).startswith("engram-mcp") for p in parts)


def is_out(name: str, spec) -> bool:
    """Out of every harness: a direct engram, or a retired name."""
    return is_direct_engram(name, spec) or name in RETIRED


# ── no dead doors in a seat (plan 459, fix 4) ─────────────────────────────────
# Every seat listed the local Firecrawl while it was down (P-0149), so agents tried it first: 74 of 74 calls in
# 30 days answered ECONNREFUSED. A stdio server whose env names a LOOPBACK service address (a key ending in
# _URL) is probed with one TCP connect; one that refuses is left out of the seat and named in the rows. Only
# loopback is probed (a remote address may be slow, not dead), and a server with no such address is never
# probed. The record doors live on the gateway and are never dropped here. A seat rendered while a server is
# down gets it back on the next `mcp-config.sh seat` once it answers. YMIR_MCP_HEALTH=off turns the probe off.
LOOPBACK = {"localhost", "127.0.0.1", "::1", "[::1]"}


def service_urls(spec) -> list[str]:
    if not isinstance(spec, dict):
        return []
    env = spec.get("env") or {}
    return [str(v) for k, v in env.items() if str(k).upper().endswith("_URL") and re.match(r"https?://", str(v))]


def answers(url: str, timeout: float = 1.5) -> bool:
    import socket  # noqa: PLC0415
    from urllib.parse import urlsplit  # noqa: PLC0415
    u = urlsplit(url)
    host = u.hostname or ""
    port = u.port or (443 if u.scheme == "https" else 80)
    try:
        with socket.create_connection((host, port), timeout=timeout):
            return True
    except OSError:
        return False


def dead_doors(servers: dict) -> dict:
    """name → reason for each server whose loopback service address refuses a connect."""
    if os.environ.get("YMIR_MCP_HEALTH", "on") == "off":
        return {}
    from urllib.parse import urlsplit  # noqa: PLC0415
    out = {}
    for name, spec in servers.items():
        if name in RECORD_DOORS:
            continue
        for url in service_urls(spec):
            if (urlsplit(url).hostname or "") not in LOOPBACK:
                continue
            if not answers(url):
                out[name] = f"{url} does not answer"
                break
    return out


def without_down(want: dict) -> dict:
    return {n: s for n, s in want.items() if n not in DOWN}


def dropped_text(names: list[str], specs: dict) -> str:
    """Name what was taken out, keeping 'direct engram' for the engram alone (the installer counts it)."""
    eng = [n for n in names if is_direct_engram(n, specs.get(n))]
    ret = [n for n in names if n not in eng]
    parts = ([f"direct engram: {', '.join(eng)}"] if eng else []) + ([f"retired: {', '.join(ret)}"] if ret else [])
    return "; ".join(parts)


def inline_secrets(spec, path: str = "") -> list[str]:
    found: list[str] = []
    if isinstance(spec, dict):
        for k, v in spec.items():
            here = f"{path}.{k}" if path else k
            if isinstance(v, str) and SECRET_KEY.search(k) and v and not REFERENCE.match(v):
                found.append(here)
            elif isinstance(v, (dict, list)):
                found += inline_secrets(v, here)
    elif isinstance(spec, list):
        for i, v in enumerate(spec):
            found += inline_secrets(v, f"{path}[{i}]")
    return found


def pi_pair(source: str) -> list[str]:
    """The two names pi and Ymir read, as ONE set: `mcp-adapter.json` (Ymir's tools, and the MCP
    gateway on a seat whose builtin MCP is off) and `mcp.json` (pi 1.3+'s own file)."""
    d = os.path.dirname(os.path.abspath(source))
    return [os.path.join(d, "mcp-adapter.json"), os.path.join(d, "mcp.json")]


def canonical(gateway_port: str, source: str) -> dict:
    """pi's set — the one source — with the direct engram dropped and the record
    doors pointed at this body's gateway."""
    base = f"http://127.0.0.1:{gateway_port}/mcp"
    src = load_json(source, {}) if source else {}
    servers = copy.deepcopy(src.get("mcpServers") or src.get("servers") or {})
    # ── A SERVER SEATED IN EITHER PI FILE IS IN THE SET (2026-11-20) ────────────────────────
    # The set was taken from `mcp-adapter.json` ALONE, so a server the operator added where pi's
    # own documentation says to put it (`~/.pi/agent/mcp.json`, url + Authorization) never reached
    # the adapter — the file the MCP gateway reads on a seat whose builtin MCP is off — and
    # `mcp({ server: "gimle" })` answered not found while the json plainly named it. The two files
    # are ONE set: the source keeps its own spec on a shared name, the sibling fills in the rest,
    # and every harness is seated from the union so no seat carries half a list.
    if source:
        for sibling in pi_pair(source):
            if os.path.abspath(sibling) == os.path.abspath(source):
                continue
            other = load_json(sibling, {}) or {}
            for name, spec in (other.get("mcpServers") or other.get("servers") or {}).items():
                servers.setdefault(name, copy.deepcopy(spec))
    servers = {n: s for n, s in servers.items() if not is_out(n, s)}
    for door in RECORD_DOORS:
        servers[door] = {"url": f"{base}/{door}"}
    if "ymir" in servers:
        servers["ymir"] = door_on_pin(servers["ymir"])
    servers.setdefault("firecrawl", {"command": "npx", "args": ["-y", "firecrawl-mcp"],
                                     "env": {"FIRECRAWL_API_URL": "http://localhost:3002"}})
    fc_url = huginn_firecrawl_url()
    if fc_url and isinstance(servers.get("firecrawl"), dict):
        # Huginn's Firecrawl address is configuration, not a literal in a synced file (plan 373, RULES/07).
        servers["firecrawl"].setdefault("env", {})["FIRECRAWL_API_URL"] = fc_url
    if "a2abridge" in servers:
        servers["a2abridge"] = a2a_on_session_wrapper(servers["a2abridge"])
    # The browser door (plan 373): one headless Playwright for every harness, resolved at run time.
    servers["playwright"] = {"command": os.path.join(stable_root(), "bin", "seat", "playwright-mcp-launch.sh"),
                             "args": []}
    return servers


def huginn_firecrawl_url() -> str:
    """YMIR_FIRECRAWL_URL from the environment, else from the home's config/huginn.env (KEY=value lines,
    read and never sourced). Empty means: leave the source's own address (default http://localhost:3002)."""
    v = os.environ.get("YMIR_FIRECRAWL_URL", "")
    if v:
        return v
    home = os.environ.get("YMIR_HOME") or os.path.join(HOME, "Documents", "ymirhome")
    try:
        for line in open(os.path.join(home, "config", "huginn.env")):
            m = re.match(r"\s*YMIR_FIRECRAWL_URL\s*=\s*[\"']?([^\"'\s]+)", line)
            if m:
                v = m.group(1)
    except OSError:
        pass
    return v


def a2a_on_session_wrapper(spec):
    """A raw ``a2abridge bridge -bind <host>:8391`` entry gives every session the same port, id and
    state dir, so the second session cannot bind and its MCP child answers CONNECTION_CLOSED
    (measured 2026-11-25; plan 303 §12.3 step 6 wrote the wrapper, nothing seated it for the other
    harnesses). Re-point it at ``bin/bridge/a2a-bridge-session.sh``, which gives each session its own
    identity, free port and inbox. The env (directory, advertise host) is kept."""
    if not isinstance(spec, dict):
        return spec
    cmd = str(spec.get("command") or "")
    args = [str(a) for a in (spec.get("args") or [])]
    # THE WRAPPER ITSELF FOLLOWS THE PIN (2026-12-12). An entry already on the wrapper was left as written, and
    # it was written through a RELEASE path (``…/releases/d0d5e2cca05c/bin/bridge/a2a-bridge-session.sh``). When
    # that release was reaped, every harness on two seats failed to start the bridge (ENOENT). An entry on the
    # wrapper anywhere but the stable root is re-pointed there; its args and env are kept.
    if os.path.basename(cmd) == "a2a-bridge-session.sh":
        want = os.path.join(stable_root(), "bin", "bridge", "a2a-bridge-session.sh")
        if cmd == want:
            return spec
        out = dict(spec)
        out["command"] = want
        return out
    if os.path.basename(cmd) != "a2abridge" or not args or args[0] != "bridge":
        return spec
    out = {k: v for k, v in spec.items() if k not in ("command", "args")}
    out["command"] = os.path.join(stable_root(), "bin", "bridge", "a2a-bridge-session.sh")
    out["args"] = []
    return out


def portable(servers: dict, with_ymir: bool) -> tuple[dict, list[str]]:
    """The set another harness receives: no literal secret travels."""
    out, held = {}, []
    for name, spec in servers.items():
        bad = inline_secrets(spec)
        if bad:
            held.append(f"{name} ({', '.join(bad)})")
            continue
        out[name] = spec
    if with_ymir and "ymir" not in out:
        out["ymir"] = {"command": "python3", "args": [os.path.join(stable_root(), "bin", "mcp", "ymir-mcp.py")]}
    return out, held


DOOR_TAIL = ("bin", "mcp", "ymir-mcp.py")


def pin_root() -> str:
    """The pin as its LINK path (``~/ymir-runtime``), never the release it resolves to — so an update
    that flips the link moves every harness with it (plan 317 slice 1). Read from the ONE resolver
    (``ymir_runtime.paths.runtime_pin_dir``: ``YMIR_RUNTIME_DIR``, then ``runtime.env``, then the
    seated default). Empty when no pin carries the door."""
    pinned = os.environ.get("YMIR_RUNTIME_DIR", "")
    if not pinned:
        src = os.path.join(ROOT, "src")
        if src not in sys.path:
            sys.path.insert(0, src)
        try:
            from ymir_runtime import paths as _paths  # noqa: PLC0415 — the core is optional here
            pinned = str(_paths.runtime_pin_dir())
        except Exception as exc:  # noqa: BLE001 — named, then the old road
            print(f"mcp-config-seat: the pin resolver did not answer ({exc}) — using the checkout", file=sys.stderr)
            pinned = ""
    if pinned and pinned != "." and os.path.isfile(os.path.join(pinned, *DOOR_TAIL)):
        return pinned
    return ""


def door_on_pin(spec):
    """The ``ymir`` door re-pointed at the pin's link path. A spec that is not Ymir's door, or a seat
    with no pin, is returned unchanged."""
    pin = pin_root()
    if not pin or not isinstance(spec, dict):
        return spec
    target = os.path.join(pin, *DOOR_TAIL)
    args = [str(a) for a in (spec.get("args") or [])]
    if not any(tuple(a.split(os.sep)[-3:]) == DOOR_TAIL for a in args):
        return spec
    out = dict(spec)
    out["args"] = [target if tuple(a.split(os.sep)[-3:]) == DOOR_TAIL else a for a in args]
    return out


def stable_root() -> str:
    """The checkout a harness should keep pointing at: the pinned runtime when one is
    recorded, else the MAIN checkout — never a Yggdrasil worktree that is reaped later."""
    pinned = pin_root()
    if pinned:
        return pinned
    try:
        common = subprocess.run(["git", "-C", ROOT, "rev-parse", "--path-format=absolute", "--git-common-dir"],
                                capture_output=True, text=True, timeout=10).stdout.strip()
        main = os.path.dirname(common) if common.endswith("/.git") else ""
        if main and os.path.isfile(os.path.join(main, "bin", "mcp", "ymir-mcp.py")):
            return main
    except Exception:
        pass
    return ROOT


# ── per-harness formats ───────────────────────────────────────────────────────

def fmt_pi(spec: dict) -> dict:
    if "url" in spec:
        return {"url": spec["url"], **({"headers": spec["headers"]} if spec.get("headers") else {})}
    e = {"command": spec.get("command"), "args": list(spec.get("args") or [])}
    if spec.get("env"):
        e["env"] = dict(spec["env"])
    return e


def fmt_opencode(spec: dict) -> dict:
    if "url" in spec:
        e = {"type": "remote", "url": spec["url"], "enabled": True}
        if spec.get("headers"):
            e["headers"] = dict(spec["headers"])
        return e
    return {"type": "local", "command": [spec.get("command"), *(spec.get("args") or [])],
            "environment": dict(spec.get("env") or {}), "enabled": True}


def fmt_claude(spec: dict) -> dict:
    if "url" in spec:
        e = {"type": "http", "url": spec["url"]}
        if spec.get("headers"):
            e["headers"] = dict(spec["headers"])
        return e
    return {"type": "stdio", "command": spec.get("command"), "args": list(spec.get("args") or []),
            "env": dict(spec.get("env") or {})}


def toml_str(v: str) -> str:
    return json.dumps(v, ensure_ascii=False)


def fmt_codex(name: str, spec: dict) -> str:
    lines = [f"[mcp_servers.{name}]"]
    if "url" in spec:
        lines.append(f"url = {toml_str(spec['url'])}")
    else:
        lines.append(f"command = {toml_str(str(spec.get('command')))}")
        lines.append("args = [" + ", ".join(toml_str(str(a)) for a in (spec.get("args") or [])) + "]")
        if spec.get("env"):
            lines.append("env = { " + ", ".join(f"{toml_str(k)} = {toml_str(str(v))}"
                                                 for k, v in spec["env"].items()) + " }")
    return "\n".join(lines)


# ── the seats ─────────────────────────────────────────────────────────────────

def seat_json_map(harness: str, path: str, key: str, want: dict, fmt, check: bool,
                  create: bool, drop_down: bool = True) -> None:
    """A named merge into a JSON file's server map (pi, opencode, cursor)."""
    global drift
    if not os.path.exists(path) and not create:
        say(harness, "skip", f"no {path}")
        return
    doc = load_json(path, None)
    if doc is None and os.path.exists(path):
        say(harness, "fail", f"{path} does not parse — left untouched")
        drift += 1
        return
    doc = doc or {}
    cur = doc.get(key) if isinstance(doc.get(key), dict) else {}
    new = dict(cur)
    stale = [n for n, s in cur.items() if is_out(n, s) or (drop_down and n in DOWN)]
    for n in stale:
        del new[n]
    for n, s in want.items():
        new[n] = fmt(s)
    if new == cur:
        say(harness, "current", f"{path}: {len(want)} server(s) of the set, engram-free")
        return
    changed = sorted(n for n in set(new) | set(cur) if new.get(n) != cur.get(n))
    if DRY_RUN:
        import difflib  # noqa: PLC0415
        after = dict(doc)
        after[key] = new
        before_t = json.dumps(doc, indent=2).splitlines(keepends=True)
        after_t = json.dumps(after, indent=2).splitlines(keepends=True)
        sys.stdout.write("".join(difflib.unified_diff(before_t, after_t, f"{path} (now)", f"{path} (after)")))
        say(harness, "dry-run", f"{path}: would change {', '.join(changed)} — nothing written")
        return
    if check:
        drift += 1
        say(harness, "stale", f"{path}: would change {', '.join(changed)}"
            + (f" (drops {dropped_text(stale, cur)})" if stale else ""))
        return
    backup(path)
    doc[key] = new
    write_json(path, doc)
    say(harness, "seated", f"{path}: {', '.join(changed)}"
        + (f" · dropped {dropped_text(stale, cur)}" if stale else ""))


def quiet_ui(spec: dict) -> dict:
    """pi's adapter opens a UI window per call unless `openUi` is false — in a browser, a tab per call
    (the operator's plan 324 F11; the adapter's `ui-session.ts` reads `MCP_UI_VIEWER` and the per-server
    `openUi`). The house's default is no window: seated by install and by every update, never by hand on
    one box. A server the operator set `openUi: true` on keeps it — the switch is per server on purpose."""
    out = dict(spec)
    out.setdefault("openUi", False)
    return out


def pi_native(spec: dict) -> dict:
    """Pi's own ``mcp.json`` has no ``openUi`` field: the adapter ignores it there and reports the
    file at startup (its Pi translator keeps only the fields Pi defines). The adapter's own
    ``mcp-adapter.json`` carries ``openUi``; this file never should."""
    out = dict(spec)
    out.pop("openUi", None)
    return out


def seat_pi(want: dict, check: bool, source: str) -> None:
    if not have("pi") and not os.path.exists(source):
        say("pi", "absent", "no pi on this host")
        return
    d = os.path.dirname(source)
    for p in (os.path.join(d, "mcp-adapter.json"), os.path.join(d, "mcp.json")):
        # pi IS the source: its own specs are kept whole (an oauth block stays where the
        # operator put it); only the engram and the retired names are dropped and the
        # record doors re-pointed. `openUi` belongs only in the adapter's own file.
        fmt = quiet_ui if os.path.basename(p) == "mcp-adapter.json" else pi_native
        seat_json_map("pi", p, "mcpServers", want, fmt, check, create=True, drop_down=False)


def seat_opencode(want: dict, check: bool) -> None:
    glob = os.path.join(HOME, ".config", "opencode", "opencode.json")
    if not have("opencode") and not os.path.exists(glob):
        say("opencode", "absent", "no opencode on this host")
        return
    seat_json_map("opencode", glob, "mcp", want, fmt_opencode, check, create=have("opencode"))
    repo = os.path.join(ROOT, "opencode.json")
    if os.path.exists(repo):
        seat_json_map("opencode", repo, "mcp", want, fmt_opencode, check, create=False)


def seat_cursor(want: dict, check: bool) -> None:
    d = os.path.join(HOME, ".cursor")
    if not (have("cursor-agent") or have("cursor") or os.path.isdir(d)):
        say("cursor", "absent", "no cursor on this host")
        return
    seat_json_map("cursor", os.path.join(d, "mcp.json"), "mcpServers", want, fmt_pi, check, create=True)


def seat_claude(want: dict, check: bool) -> None:
    """User scope through the CLI: `claude mcp add-json --scope user`. Never a blind edit
    of ~/.claude.json, which the running app rewrites."""
    global drift
    if not have("claude"):
        say("claude", "absent", "no claude on this host")
        return
    state = load_json(os.path.join(HOME, ".claude.json"), {})
    cur = state.get("mcpServers") or {}
    stale = [n for n, s in cur.items() if is_out(n, s) or n in DOWN]
    pending = [n for n, s in want.items() if cur.get(n) != fmt_claude(s)]
    # Local (per-project) engram entries are the operator's file to mend; name them.
    local = sorted({n for p in (state.get("projects") or {}).values()
                    for n, s in ((p or {}).get("mcpServers") or {}).items() if is_direct_engram(n, s)})
    if local:
        say("claude", "note", "a project-scoped direct engram remains — claude mcp remove --scope local engram, in that project")
    if not pending and not stale:
        say("claude", "current", f"user scope carries the {len(want)} server(s) of the set, engram-free")
        return
    if check:
        drift += 1
        say("claude", "stale", f"user scope would change {', '.join(sorted(pending + stale))}"
            + (f" (drops {dropped_text(stale, cur)})" if stale else ""))
        return
    backup(os.path.join(HOME, ".claude.json"))
    done, failed = [], []
    for n in stale:
        r = subprocess.run(["claude", "mcp", "remove", "--scope", "user", n], capture_output=True, text=True)
        (done if r.returncode == 0 else failed).append(f"-{n}")
    for n in pending:
        if n in cur:
            subprocess.run(["claude", "mcp", "remove", "--scope", "user", n], capture_output=True, text=True)
        r = subprocess.run(["claude", "mcp", "add-json", "--scope", "user", n, json.dumps(fmt_claude(want[n]))],
                           capture_output=True, text=True)
        (done if r.returncode == 0 else failed).append(n)
    if failed:
        drift += 1
        say("claude", "fail", f"claude mcp refused: {', '.join(failed)}")
    say("claude", "seated", f"user scope: {', '.join(done) or 'nothing'}")


def codex_strip_tables(text: str, names: set[str]) -> tuple[str, list[str]]:
    """Remove [mcp_servers.<name>] (and its sub-tables) for the named servers."""
    out, dropped, skip = [], [], False
    hdr = re.compile(r"^\s*\[+\s*([^\]]+?)\s*\]+\s*$")
    for line in text.splitlines(keepends=True):
        m = hdr.match(line)
        if m:
            parts = m.group(1).split(".")
            skip = len(parts) >= 2 and parts[0] == "mcp_servers" and parts[1].strip('"') in names
            if skip and len(parts) == 2:
                dropped.append(parts[1].strip('"'))
        if not skip:
            out.append(line)
    return "".join(out), dropped


def seat_codex(want: dict, check: bool) -> None:
    global drift
    if not have("codex"):
        say("codex", "absent", "no codex on this host")
        return
    path = os.path.join(HOME, ".codex", "config.toml")
    text = open(path).read() if os.path.exists(path) else ""
    # take our own block out, then read what the operator owns
    pat = re.compile(re.escape(CODEX_BEGIN) + r".*?" + re.escape(CODEX_END) + r"\n?", re.S)
    outside = pat.sub("", text)
    try:
        import tomllib
        theirs = (tomllib.loads(outside).get("mcp_servers") or {})
    except Exception:
        theirs = {}
    engram_names = {n for n, s in theirs.items() if is_out(n, s)}
    outside, dropped = codex_strip_tables(outside, engram_names)
    # the codex plugin already serves the ymir doors; a second `ymir` table would shadow it
    mine = {n: s for n, s in want.items() if n not in theirs and n != "ymir"}
    kept = sorted(n for n in want if n in theirs and n not in engram_names)
    block = ""
    if mine:
        block = CODEX_BEGIN + "\n" + "\n\n".join(fmt_codex(n, s) for n, s in sorted(mine.items())) + "\n" + CODEX_END + "\n"
    new = outside.rstrip("\n") + ("\n\n" + block if block else "\n")
    if new == text or new.rstrip("\n") == text.rstrip("\n"):
        say("codex", "current", f"{path}: {len(mine)} server(s) in the managed block"
            + (f" · yours kept: {', '.join(kept)}" if kept else ""))
        return
    if check:
        drift += 1
        say("codex", "stale", f"{path}: the managed block would be rewritten"
            + (f" (drops {dropped_text(dropped, theirs)})" if dropped else ""))
        return
    backup(path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as fh:
        fh.write(new)
    say("codex", "seated", f"{path}: {len(mine)} server(s) in the managed block"
        + (f" · dropped {dropped_text(dropped, theirs)}" if dropped else "")
        + (f" · yours kept: {', '.join(kept)}" if kept else ""))


def hermes_ledger_path() -> str:
    """The Hermes seat's side ledger of what Ymir owns (src/ymir_runtime/hermes/common.py owned_ledger)."""
    if os.environ.get("YMIR_HERMES_LEDGER"):
        return os.environ["YMIR_HERMES_LEDGER"]
    return os.path.join(os.environ.get("HERMES_HOME") or os.path.join(HOME, ".hermes"), ".ymir-owned.json")


def seat_hermes(check: bool) -> None:
    """Drop direct engram and retired names, and disable a DOWN server Ymir owns (plan 459, fix 4).

    The adds are `bin/seat/hermes-seat.sh`'s (it probes the same way and never seats a DOWN server). A dead
    entry the side ledger records as Ymir's is disabled, never deleted, and marked `held` there, so the Hermes
    seat enables it again once it answers; an entry the operator owns is left alone.
    """
    global drift
    path = os.environ.get("HERMES_CONFIG") or os.path.join(HOME, ".hermes", "config.yaml")
    if not have("hermes") and not os.path.exists(path):
        say("hermes", "absent", "no hermes on this host")
        return
    if not os.path.exists(path):
        say("hermes", "skip", f"no {path} (bin/seat/hermes-seat.sh seats it)")
        return
    try:
        import yaml
    except Exception:
        say("hermes", "skip", "PyYAML missing — cannot read the hermes config")
        return
    doc = yaml.safe_load(open(path)) or {}
    srv = doc.get("mcp_servers") or {}
    stale = [n for n, s in srv.items() if is_out(n, s)]
    led_path = hermes_ledger_path()
    ledger = load_json(led_path, {}) if DOWN else {}
    owned = (ledger.get("mcp_servers") or {}) if isinstance(ledger, dict) else {}
    dead = sorted(n for n in DOWN if n in owned and isinstance(srv.get(n), dict) and n not in stale
                  and srv[n].get("enabled", True))
    if not stale and not dead:
        say("hermes", "current", "engram-free, no dead server enabled (adds: bin/seat/hermes-seat.sh, from the same pi source)")
        return
    what = "; ".join(([f"drop {dropped_text(stale, srv)}"] if stale else [])
                     + ([f"disable dead: {', '.join(dead)}"] if dead else []))
    if check:
        drift += 1
        say("hermes", "stale", f"would {what}")
        return
    backup(path)
    for n in stale:
        del srv[n]
    for n in dead:
        srv[n]["enabled"] = False
    tmp = path + ".seat.tmp"
    with open(tmp, "w") as fh:
        yaml.safe_dump(doc, fh, sort_keys=False)
    os.replace(tmp, path)
    if dead:
        for n in dead:
            owned[n]["state"] = "held"
        backup(led_path)
        write_json(led_path, ledger)
    say("hermes", "seated", what.replace("drop ", "dropped ", 1).replace("disable dead", "disabled dead"))


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        print("usage: mcp-config-seat.py <gateway-port> <pi-source> seat [--check] | pi [--check] | harness <name>", file=sys.stderr)
        return 2
    port, source, action, rest = argv[0], argv[1], argv[2], argv[3:]
    full = canonical(port, source)
    if action == "harness":
        name = rest[0] if rest else "pi"
        if name == "pi":
            print(json.dumps({"mcpServers": {n: fmt_pi(s) for n, s in full.items()}}, indent=2))
            return 0
        want, _ = portable(full, with_ymir=True)
        if name == "opencode":
            print(json.dumps({"mcp": {n: fmt_opencode(s) for n, s in want.items()}}, indent=2))
        elif name == "claude":
            print(json.dumps({"mcpServers": {n: fmt_claude(s) for n, s in want.items()}}, indent=2))
        elif name == "cursor":
            print(json.dumps({"mcpServers": {n: fmt_pi(s) for n, s in want.items()}}, indent=2))
        elif name == "codex":
            print("\n\n".join(fmt_codex(n, s) for n, s in sorted(want.items()) if n != "ymir"))
        else:
            print(f"error: unknown harness {name} (pi|opencode|claude|cursor|codex)", file=sys.stderr)
            return 2
        return 0
    check = "--check" in rest or DRY_RUN
    if action in ("seat", "claude"):
        DOWN.update(dead_doors(full))
        for n, why in sorted(DOWN.items()):
            say("health", "held", f"{n} left out of every harness but pi: {why} (raise it, then run mcp-config.sh seat)")
    if action == "claude":
        # The Claude half alone, for callers that name it (`harness-extensions-install.sh`,
        # migration `0018-the-home-pulls-first`). It is the SAME law as `seat`: the set with
        # no direct engram, seated through `claude mcp --scope user`.
        want, held = portable(full, with_ymir=True)
        seat_claude(without_down(want), check)
        for h, st, dt in rows:
            print(f'  "{h}","{st}","{dt}"')
        if held:
            say("secrets", "held", "not copied to Claude (a literal secret in the spec): " + "; ".join(held))
        return 1 if check and drift else 0
    if action == "pi":
        # `mcp-config.sh write`: the pi half alone, plus the resolved rail as advisory
        # metadata under `ymir` (harnesses read `mcpServers` and ignore it).
        seat_pi(full, check, source)
        rail = os.environ.get("YMIR_MCP_RAIL_JSON", "")
        if rail and not check:
            d = os.path.dirname(source)
            for p in (os.path.join(d, "mcp-adapter.json"), os.path.join(d, "mcp.json")):
                doc = load_json(p, None)
                if isinstance(doc, dict) and doc.get("ymir") != json.loads(rail):
                    doc["ymir"] = json.loads(rail)
                    write_json(p, doc)
        for h, st, dt in rows:
            print(f'  "{h}","{st}","{dt}"')
        return 1 if check and drift else 0
    if action != "seat":
        print(f"error: unknown action {action}", file=sys.stderr)
        return 2
    want, held = portable(full, with_ymir=True)
    want = without_down(want)
    seat_pi(full, check, source)
    seat_opencode(want, check)
    seat_claude(want, check)
    seat_cursor(want, check)
    seat_codex(want, check)
    seat_hermes(check)
    if held:
        say("secrets", "held", "not copied to other harnesses (a literal secret in the spec; move it to a reference): "
            + "; ".join(held))
    print(f"mcp_seat[{len(rows)}]{{harness,state,detail}}:")
    for h, s, d in rows:
        print(f'  "{h}","{s}","{d}"')
    if check and drift:
        print("help: bin/bridge/mcp-config.sh seat (a named merge; every changed file is backed up first)")
        return 1
    return 1 if any(s == "fail" for _, s, _ in rows) else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
