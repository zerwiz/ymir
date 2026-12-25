#!/usr/bin/env python3
"""apps.py — one door over every app: list · install · update · check · rollback · remove.

The Allfather, 2026-11-18: "we need installation and update logic for all apps" · "i dont
wanna them come into the apps folder anymore if installed they need their own places."

An app that has its own repo with the app contract (`contract: 1` in config/app-repos.yaml)
is installed into ITS OWN home, never into Ymir's `apps/` and never into the pin:

  $YMIR_APPS_HOME/<home>/repo/              the clone — fetched, never built in
  $YMIR_APPS_HOME/<home>/releases/<sha>/    one built, checked copy per update
  $YMIR_APPS_HOME/<home>/current, previous  the two links a flip moves

The release mechanics live HERE, once: fetch → export the sha into releases/<sha> → the
app's own `install.sh` builds in place → `install.sh --check` on the new release → flip
`current` only on green → keep the last three releases. An app's own `update.sh`, when
it has one, replaces the build step only. State and config live in the XDG dirs and are
never inside a release, so no update, rollback or remove can touch them.

While the desk is in a call (`bin/desk/in-call.sh holder` prints anything) an update
BUILDS but does not flip and restarts nothing; the flip waits, named, for the next run.

An app still in Ymir's tree (`contract: 0`) is on the legacy road: this door reports it
and installs nothing — its own slice brings its installer.
"""

from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print('apps.py — one door over every app: list · install · update · check · preflight · apparmor · rollback · remove.')
    raise SystemExit(0)
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import io
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
KEEP = 3


def apps_home() -> Path:
    env = os.environ.get("YMIR_APPS_HOME")
    if env:
        return Path(env).expanduser()
    data = os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local/share")
    return Path(data) / "ymir-apps"


def forbidden_roots() -> list[Path]:
    """Where an install may never write: Ymir's apps/ and the pin's."""
    pin = Path(os.environ.get("YMIR_RUNTIME_DIR") or Path.home() / "ymir-runtime")
    return [ROOT / "apps", pin / "apps", pin.resolve() / "apps" if pin.exists() else pin / "apps"]


def guard_home(home: Path) -> None:
    real = home.resolve() if home.exists() else home.absolute()
    for bad in forbidden_roots():
        try:
            bad_real = bad.resolve() if bad.exists() else bad.absolute()
        except OSError:
            continue
        if real == bad_real or bad_real in real.parents:
            raise Refusal(f"the apps home {home} sits inside {bad} — an installed app never lands in apps/ "
                          "(the Allfather, 2026-11-18)", "set YMIR_APPS_HOME outside the Ymir tree and the pin")


class Refusal(Exception):
    def __init__(self, reason: str, help: str = ""):
        super().__init__(reason)
        self.reason, self.help = reason, help


# ── the registry ─────────────────────────────────────────────────────────────

def registry() -> list[dict]:
    """config/app-repos.yaml, read without a YAML library: one block per `- id:`,
    `key: value` lines, and the `git: { … }` inline dict."""
    reg = Path(os.environ.get("YMIR_APP_REGISTRY") or ROOT / "config" / "app-repos.yaml")
    apps, cur = [], None
    for line in reg.read_text().splitlines():
        if line.startswith("- id:"):
            cur = {"id": line.split(":", 1)[1].strip()}
            apps.append(cur)
        elif cur is not None and re.match(r"^  [a-z_]+:", line):
            key, val = line.strip().split(":", 1)
            val = re.sub(r"\s+#.*$", "", val).strip()
            if key == "git":
                cur["git"] = dict(re.findall(r"([a-z_]+):\s*([^,}\s]+)", val))
            else:
                cur[key] = val
    for a in apps:
        a.setdefault("home", a["id"])
        a["contract"] = int(a.get("contract") or 0)
    return apps


def find(name: str) -> dict:
    for a in registry():
        if name in (a["id"], a["home"]):
            return a
    raise Refusal(f"no app {name!r} in the registry", "bin/apps/apps.sh list")


def repo_url(app: dict) -> str:
    g = app.get("git") or {}
    if os.environ.get(f"YMIR_APP_{app['id'].upper().replace('-', '_')}_REPO"):
        return os.environ[f"YMIR_APP_{app['id'].upper().replace('-', '_')}_REPO"]
    return f"https://{g.get('host', 'github.com')}/{g.get('owner')}/{g.get('repo')}.git"


# ── small helpers ────────────────────────────────────────────────────────────

def sh(cmd: list[str], cwd: Path | None = None, env: dict | None = None, timeout: int = 1800) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True, timeout=timeout)


def in_call() -> bool:
    door = Path(os.environ.get("YMIR_DESK_DOOR") or ROOT / "bin" / "desk" / "in-call.sh")
    if not door.is_file():
        return False
    out = sh(["bash", str(door), "holder"], timeout=30)
    return bool(out.stdout.strip())


def app_env(app: dict, release: Path) -> dict:
    env = os.environ.copy()
    state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / app["home"]
    config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / app["home"]
    env.update({"YMIR_APP_NAME": app["home"], "YMIR_APP_RELEASE": str(release),
                "YMIR_APP_STATE_DIR": str(state), "YMIR_APP_CONFIG_DIR": str(config),
                "YMIR_APPS_HOME": str(apps_home())})
    # Ymir for the app to borrow from: the PIN when this seat has one (what every unit runs), else the tree running
    # this door. A working tree handed over here is written into the app's config and dies with the tree (found
    # 2026-11-19: a test install wrote a worktree's ymir-mcp.py into the hall's agent config).
    pin = Path(os.environ.get("YMIR_RUNTIME_DIR") or Path.home() / "ymir-runtime")
    env.setdefault("YMIR_RUNTIME_DIR", str(pin if (pin / "bin").is_dir() else ROOT))
    return env


def flip(link: Path, target: Path) -> None:
    """Atomic: a new link beside the old, renamed over it."""
    tmp = link.with_name(link.name + ".new")
    if tmp.is_symlink() or tmp.exists():
        tmp.unlink()
    tmp.symlink_to(target)
    os.replace(tmp, link)


def current_sha(home: Path) -> str:
    cur = home / "current"
    return os.readlink(cur).rsplit("/", 1)[-1] if cur.is_symlink() else ""


def releases_in_use(rel: Path, proc: Path = Path("/proc")) -> set[str]:
    """The releases a live process still runs from (its cwd, its binary or a path on its command
    line). Pruning one of those pulls the floor from under a server that was never restarted onto
    `current`: Bilskirnir, 2026-12-14, answered 500 for every page because its web/dist was gone."""
    root = str(rel.resolve()) + os.sep
    used: set[str] = set()
    try:
        pids = [d for d in proc.iterdir() if d.name.isdigit()]
    except OSError:
        return used
    for d in pids:
        paths = []
        for name in ("cwd", "exe"):
            try:
                paths.append(os.readlink(d / name))
            except OSError:
                pass
        try:
            paths += (d / "cmdline").read_bytes().decode("utf-8", "replace").split("\0")
        except OSError:
            pass
        for path in paths:
            if path.startswith(root):
                used.add(path[len(root):].split(os.sep, 1)[0])
    return used


def prune(home: Path) -> list[str]:
    keep = {current_sha(home)}
    prev = home / "previous"
    if prev.is_symlink():
        keep.add(os.readlink(prev).rsplit("/", 1)[-1])
    rel = home / "releases"
    if not rel.is_dir():
        return []
    busy = releases_in_use(rel)
    olds = sorted((p for p in rel.iterdir() if p.is_dir() and p.name not in keep),
                  key=lambda p: p.stat().st_mtime, reverse=True)
    gone = []
    for p in olds[max(0, KEEP - len(keep)):]:
        if p.name in busy:
            continue
        shutil.rmtree(p)
        gone.append(p.name)
    return gone


# ── the verbs ────────────────────────────────────────────────────────────────

_ROADS: dict[str, str] = {}


def roads() -> dict[str, str]:
    if not _ROADS:
        out = sh(["bash", str(ROOT / "bin" / "apps" / "app-path.sh"), "--list"], timeout=60)
        for line in out.stdout.splitlines():
            m = re.match(r'\s+"([^"]+)","([^"]+)"', line)
            if m:
                _ROADS[m.group(1)] = m.group(2)
    return _ROADS


def row(app: dict) -> dict:
    home = apps_home() / app["home"]
    r = {"app": app["id"], "kind": app.get("kind", "-"), "contract": app["contract"],
         "current": current_sha(home) or "-", "previous": "-", "road": "-"}
    if (home / "previous").is_symlink():
        r["previous"] = os.readlink(home / "previous").rsplit("/", 1)[-1]
    r["road"] = roads().get(app["id"], "-")
    if app.get("status") == "archived":
        r["road"] = "archived"
    return r


def cmd_list(_args) -> tuple[int, list]:
    return 0, [row(a) for a in registry()]


def _legacy(app: dict) -> dict:
    return {"app": app["id"], "state": "legacy",
            "detail": f"still in Ymir's tree (apps/{app.get('repo', '').removeprefix('apps/')}); its slice brings "
                      "its own installer — nothing installed, and nothing ever written under apps/"}


def seat_role() -> str:
    """This seat's role (heart · forge · dev · hand), read once from the fleet registry by bin/fleet/role.sh."""
    if "role" not in _ROADS_ROLE:
        door = ROOT / "bin" / "fleet" / "role.sh"
        out = sh(["bash", str(door), "resolve"], timeout=30) if door.is_file() else None
        _ROADS_ROLE["role"] = (out.stdout.strip().splitlines() or [""])[-1] if out and out.returncode == 0 else ""
    return os.environ.get("YMIR_ROLE") or _ROADS_ROLE["role"]


_ROADS_ROLE: dict[str, str] = {}


def seat_has_desk() -> bool:
    """True when this seat has a desk/window (the dev role); heart, forge and hand have none.
    An unknown role stays strict so CI and a fresh checkout keep the window checks."""
    raw = os.environ.get("YMIR_DESK_ROLE") or os.environ.get("YMIR_ROLE") or seat_role()
    roles = {r.strip() for r in (raw or "").split(",") if r.strip()}
    if not roles:
        return True
    return "dev" in roles


def default_here(app: dict) -> bool:
    """`install_default:` is `true` (every seat), or a list of roles (`heart, dev`): the roles that carried the app
    while it lived in the tree. A sweep installs a missing app only where it is a default."""
    val = str(app.get("install_default", "")).strip().lower()
    if val in ("", "false", "no"):
        return False
    if val in ("true", "yes", "all"):
        return True
    return seat_role() in {r.strip() for r in val.split(",") if r.strip()}


def install(app: dict, check: bool = False) -> dict:
    if app.get("status") == "archived":
        return {"app": app["id"], "state": "archived", "detail": "a record, never installed"}
    if app["contract"] < 1:
        return _legacy(app)
    home = apps_home() / app["home"]
    guard_home(apps_home())
    if (home / "current").is_symlink():
        return {"app": app["id"], "state": "installed", "detail": f"current {current_sha(home)} — use update"}
    if check:
        return {"app": app["id"], "state": "absent", "detail": f"a full run clones {repo_url(app)} into {home}"}
    home.mkdir(parents=True, exist_ok=True)
    if not (home / "repo" / ".git").is_dir():
        out = sh(["git", "clone", "-q", repo_url(app), str(home / "repo")])
        if out.returncode != 0:
            raise Refusal(f"clone of {repo_url(app)} failed", out.stderr.strip()[-400:])
    return update(app)


def _export(repo: Path, sha: str, dest: Path) -> None:
    data = subprocess.run(["git", "-C", str(repo), "archive", "--format=tar", sha],
                          capture_output=True, check=True).stdout
    dest.mkdir(parents=True)
    with tarfile.open(fileobj=io.BytesIO(data)) as tar:
        tar.extractall(dest, filter="data")


def _origin_has(repo: Path, branch: str) -> bool:
    """True while `branch` is still on origin (a merged candidate branch is deleted there)."""
    out = sh(["git", "-C", str(repo), "ls-remote", "--exit-code", "--heads", "origin", branch])
    return out.returncode == 0


def update(app: dict, check: bool = False, sweeping: bool = False, ref: str = "") -> dict:
    """Fetch, build, check and flip. `ref` (RULES/59, plan 429) installs a candidate branch or commit instead of the
    app's default branch, and marks the app as ON that candidate so a plain update or the sweep leaves it standing
    until the branch has left origin (merged), when the next update follows the default branch again."""
    if app.get("status") == "archived":
        return {"app": app["id"], "state": "archived", "detail": "never updated"}
    if app["contract"] < 1:
        return _legacy(app)
    home = apps_home() / app["home"]
    guard_home(apps_home())
    repo = home / "repo"
    if not (repo / ".git").is_dir():
        # `update --all` (Gróa's sweep) installs a missing app only when the registry says every seat
        # should have it (`install_default: true` — an app that every seat carried while it lived in the
        # tree). Any other app is installed by the operator's own `apps.sh install <app>`.
        if sweeping and not default_here(app):
            return {"app": app["id"], "state": "not installed", "detail": f"by choice — apps.sh install {app['id']}"}
        return install(app, check=check)
    branch = (app.get("git") or {}).get("default_branch", "main")
    marker = home / "candidate-ref"
    if not ref and marker.is_file():
        held = marker.read_text().strip()
        if _origin_has(repo, held):
            return {"app": app["id"], "state": "on candidate",
                    "detail": f"{held} — a plain update leaves it standing until that branch is merged and gone; "
                              f"apps.sh update {app['id']} --ref <other> moves it"}
        marker.unlink(missing_ok=True)
    if ref:
        if not re.fullmatch(r"[A-Za-z0-9._/@+-]{1,200}", ref) or ref.startswith(("-", "/")) or ".." in ref:
            raise Refusal(f"{ref!r} is not a branch or commit name", "a name or a hex commit, no spaces or dots-dots")
        out = sh(["git", "-C", str(repo), "fetch", "-q", "origin", ref])
        if out.returncode != 0:
            raise Refusal(f"fetch of {app['id']} at {ref} failed", out.stderr.strip()[-400:])
        sha = sh(["git", "-C", str(repo), "rev-parse", "--short=12", "FETCH_HEAD"]).stdout.strip()
    else:
        out = sh(["git", "-C", str(repo), "fetch", "-q", "origin", branch])
        if out.returncode != 0:
            raise Refusal(f"fetch of {app['id']} failed", out.stderr.strip()[-400:])
        sha = sh(["git", "-C", str(repo), "rev-parse", "--short=12", f"origin/{branch}"]).stdout.strip()
    if sha == current_sha(home):
        step = sandbox_step(app)
        if ref:
            marker.write_text(ref + "\n")
        return {"app": app["id"], "state": "current", "detail": sha + (f" · {step}" if step else "")}
    if check:
        return {"app": app["id"], "state": "behind", "detail": f"{current_sha(home) or 'none'} -> {sha}"}
    release = home / "releases" / sha
    if not release.is_dir():
        _export(repo, sha, release)
    env = app_env(app, release)
    builder = release / ("update.sh" if (release / "update.sh").is_file() else "install.sh")
    if not builder.is_file():
        shutil.rmtree(release)
        raise Refusal(f"{app['id']}@{sha} carries no install.sh — not an app contract", "the app's repo owes one")
    built = sh(["bash", str(builder)], cwd=release, env=env)
    if built.returncode != 0:
        return {"app": app["id"], "state": "red", "detail": f"build of {sha} failed — current stays "
                f"{current_sha(home) or 'none'}: {(built.stderr or built.stdout).strip()[-300:]}"}
    checked = sh(["bash", str(release / "install.sh"), "--check"], cwd=release, env=env)
    if checked.returncode != 0:
        return {"app": app["id"], "state": "red", "detail": f"{sha} built but its --check is red — not flipped: "
                f"{(checked.stderr or checked.stdout).strip()[-300:]}"}
    pf = preflight(app, release=release)
    if pf["state"] != "ok":
        return {"app": app["id"], "state": "red",
                "detail": f"{sha} built but preflight refused ({pf['refusal']}): {pf['detail']} — not flipped; "
                f"current stays {current_sha(home) or 'none'}"}
    if in_call():
        (home / "pending-flip").write_text(sha + "\n")
        return {"app": app["id"], "state": "built, waiting", "detail": f"{sha} is ready; the desk is in a call, so the "
                "flip waits for the next update (desk law)"}
    if (home / "current").is_symlink():
        flip(home / "previous", Path(os.readlink(home / "current")))
    flip(home / "current", Path("releases") / sha)
    (home / "pending-flip").unlink(missing_ok=True)
    if ref:
        marker.write_text(ref + "\n")
    activated = activate(app, home)
    seated = seat_units(app, home)
    restarted = restart(app, home)
    gone = prune(home)
    step = sandbox_step(app)
    return {"app": app["id"], "state": "updated", "detail": f"current {sha}" + (f" · {activated}" if activated else "")
            + (f" · units re-seated {seated}" if seated else "")
            + (f" · restarted {restarted}" if restarted else "")
            + (f" · pruned {len(gone)}" if gone else "")
            + (f" · {step}" if step else "")}


def activate(app: dict, home: Path) -> str:
    """The app's own `activate.sh`, run from `current` after a flip (and a rollback): it re-seats
    what must name the live release — its doors on PATH, its MCP entry, its unit. Optional."""
    cur = home / "current"
    if not (cur / "activate.sh").is_file():
        return ""
    out = sh(["bash", str(cur / "activate.sh")], cwd=cur, env=app_env(app, cur), timeout=600)
    return "activated" if out.returncode == 0 else f"activate.sh failed: {(out.stderr or out.stdout).strip()[-160:]}"


def pin_paths() -> tuple[Path, Path]:
    """(the directory that holds the pin's releases/, the path a person invokes)."""
    pin = Path(os.environ.get("YMIR_RUNTIME_DIR") or Path.home() / "ymir-runtime")
    real = pin.resolve() if pin.exists() else pin
    if real.parent.name == "releases":
        root = real.parent.parent
    elif pin.parent.name == "releases":
        root = pin.parent.parent
    else:
        data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
        root = data / "ymir"
    return root, pin


def bwrap_bin() -> str:
    return os.environ.get("YMIR_BWRAP_BIN") or shutil.which("bwrap") or "/usr/bin/bwrap"


def userns_restricted() -> bool:
    knob = Path(os.environ.get("YMIR_USERNS_KNOB") or "/proc/sys/kernel/apparmor_restrict_unprivileged_userns")
    try:
        return knob.read_text().strip() == "1"
    except OSError:
        return False


def apparmor_seat() -> Path:
    return Path(os.environ.get("YMIR_APPARMOR_DIR") or "/etc/apparmor.d") / "ymir-apps"


def apparmor_config_path() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "ymir" / "apparmor-ymir-apps"


def _apparmor_template() -> str:
    shipped = ROOT / "config" / "apparmor" / "ymir-apps"
    if shipped.is_file():
        return shipped.read_text()
    return (
        "abi <abi/4.0>,\ninclude <tunables/global>\n\n"
        "profile ymir-apps-electron-apps @APPS_HOME@/*/releases/*/{,**/}node_modules/electron/dist/electron "
        "flags=(unconfined) {\n  userns,\n}\n\n"
        "profile ymir-apps-electron-pin @PIN_ROOT@/releases/*/{,**/}node_modules/electron/dist/electron "
        "flags=(unconfined) {\n  userns,\n}\n\n"
        "profile ymir-apps-electron-pin-link @PIN_LINK@/{,**/}node_modules/electron/dist/electron "
        "flags=(unconfined) {\n  userns,\n}\n\n"
        "profile ymir-apps-bwrap @BWRAP@ flags=(unconfined) {\n  userns,\n}\n")


def apparmor_text() -> str:
    pin_root, pin_link = pin_paths()
    return (_apparmor_template()
            .replace("@APPS_HOME@", str(apps_home()).rstrip("/"))
            .replace("@PIN_ROOT@", str(pin_root).rstrip("/"))
            .replace("@PIN_LINK@", str(pin_link).rstrip("/"))
            .replace("@BWRAP@", str(bwrap_bin())))


def render_apparmor_profile() -> Path:
    out = apparmor_config_path()
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(apparmor_text())
    return out


def apparmor_problems(seat: Path | None = None) -> list[str]:
    """Why the seated profile does not cover Electron and bwrap, or [] when it does."""
    seat = seat or apparmor_seat()
    if not seat.is_file():
        return [f"{seat} is absent"]
    text = seat.read_text(errors="replace")
    pin_root, pin_link = pin_paths()
    problems = []
    if "userns," not in text:
        problems.append("no userns rule")
    for label, root in (("the apps home", apps_home()), ("the pin releases", pin_root),
                        ("the pin link", pin_link), ("bwrap", bwrap_bin())):
        if str(root).rstrip("/") not in text:
            problems.append(f"does not cover {label} ({root})")
    return problems


def apparmor_status(check_only: bool = False) -> dict:
    seat = apparmor_seat()
    if not seat_has_desk():
        return {"app": "ymir-apps", "state": "skip", "refusal": "",
                "detail": "no desk/window on this seat — the window AppArmor profile is not owed"}
    if not userns_restricted():
        return {"app": "ymir-apps", "state": "skip", "refusal": "",
                "detail": "user namespaces are not restricted here — no profile needed"}
    out = apparmor_config_path()
    if not check_only:
        render_apparmor_profile()
    problems = apparmor_problems(seat)
    render = "" if out.is_file() else "bin/apps/apps.sh apparmor && "
    step = f"{render}sudo cp {out} {seat} && sudo apparmor_parser -r {seat}"
    if not problems:
        return {"app": "ymir-apps", "state": "ok", "refusal": "",
                "detail": f"seated at {seat}; covers Electron and bwrap"}
    return {"app": "ymir-apps", "state": "red", "refusal": "AppArmor", "command": step,
            "detail": "; ".join(problems) + f" — once: {step}"}


def walls_file() -> Path:
    base = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    return base / "ymir" / "room-walls.json"


def room_walls(write: bool = True) -> dict:
    """Can a shadow room be walled here? Try bwrap with a user namespace the way a room will, in a throwaway
    profile, and name the first refusal. The verdict is filed at room-walls.json so a room is checked before
    it is given work and the Needs-you page can say so (plan 446, item 3; P-0102, P-0099, P-0100)."""
    bw = Path(bwrap_bin())
    row = {"app": "shadow-rooms", "state": "walled", "refusal": "", "detail": "bwrap walls a room with a user namespace",
           "needs_you": False}
    if not (bw.is_file() and os.access(bw, os.X_OK)):
        row.update(state="unwalled", refusal="runtime download", needs_you=True,
                   detail=f"bwrap is not installed at {bw} — install the bubblewrap package; a room is not run in shadow")
    else:
        tmp = Path(tempfile.mkdtemp(prefix="ymir-preflight-"))
        try:
            env = {**os.environ, "HOME": str(tmp), "XDG_CONFIG_HOME": str(tmp / "c"),
                   "XDG_DATA_HOME": str(tmp / "d"), "XDG_STATE_HOME": str(tmp / "s"), "XDG_CACHE_HOME": str(tmp / "k")}
            rc, out = _probe([str(bw), "--unshare-user", "--ro-bind", "/", "/", "--dev", "/dev", "--", "true"], env, 15)
        finally:
            shutil.rmtree(tmp, ignore_errors=True)
        if rc != 0:
            seat = apparmor_seat()
            cfg = apparmor_config_path()
            step = f"bin/apps/apps.sh apparmor && sudo cp {cfg} {seat} && sudo apparmor_parser -r {seat}"
            refusal = "AppArmor" if userns_restricted() and apparmor_problems(seat) else classify_refusal(out)
            row.update(state="unwalled", refusal=refusal, needs_you=True,
                       detail=f"bwrap is refused a user namespace: {out.strip()[:200]} — a room is not run in shadow",
                       **({"command": step} if refusal == "AppArmor" else {}))
    if write:
        f = walls_file()
        try:
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(json.dumps({**row, "at": time.strftime("%Y-%m-%dT%H:%M:%S%z")}, indent=2) + "\n")
        except OSError:
            pass
    return row


def sandbox_step(app: dict) -> str:
    """The one root step an Electron window needs where the system refuses it a user namespace (Ubuntu), or "".
    One AppArmor profile covers every installed app, the pin and bwrap; the file is rendered here, a person installs it."""
    if app.get("kind") != "electron" or not userns_restricted() or not seat_has_desk():
        return ""
    out = render_apparmor_profile()
    seat = apparmor_seat()
    if not apparmor_problems(seat):
        return ""
    return f"its window cannot start until, once: sudo cp {out} {seat} && sudo apparmor_parser -r {seat}"


def find_electron_bin(release: Path) -> Path | None:
    names = ("electron", "electron.exe")
    candidates = [release / "node_modules" / "electron" / "dist" / n for n in names]
    candidates += [release / "electron" / "dist" / n for n in names]
    for pattern in ("node_modules/*/node_modules/electron/dist/electron",
                    "node_modules/@*/*/node_modules/electron/dist/electron"):
        candidates += list(release.glob(pattern))
    for c in candidates:
        if c.is_file() and os.access(c, os.X_OK):
            return c
    return None


def find_house_electron_bin() -> Path | None:
    """The house Electron (scripts/electron.sh / electron-lib.sh): the pin's runtime an app in its own
    home opens through, never bundled node_modules/electron. An explicit YMIR_RUNTIME_DIR is honored
    alone, so a fixture without a runtime is not rescued by the operator's real pin."""
    configured = os.environ.get("YMIR_RUNTIME_DIR")
    roots = [Path(configured).expanduser()] if configured else [Path.home() / "ymir-runtime"]
    if not configured:
        _, pin = pin_paths()
        if pin not in roots:
            roots.append(pin)
    for base in roots:
        candidates = [base]
        try:
            candidates.append(base.resolve())
        except OSError:
            pass
        for root in candidates:
            for sub in ("node_modules/electron/dist", "electron/dist"):
                for exe in ("electron", "electron.exe"):
                    c = root / sub / exe
                    if c.is_file() and os.access(c, os.X_OK):
                        return c
            current = root / "current"
            if current.is_symlink():
                try:
                    real = current.resolve()
                except OSError:
                    real = None
                if real:
                    for sub in ("node_modules/electron/dist", "electron/dist"):
                        for exe in ("electron", "electron.exe"):
                            c = real / sub / exe
                            if c.is_file() and os.access(c, os.X_OK):
                                return c
    return None


def _throwaway_env(app: dict, release: Path) -> tuple[Path, dict]:
    tmp = Path(tempfile.mkdtemp(prefix="ymir-preflight-"))
    env = os.environ.copy()
    real_config = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config")) / app["home"]
    for var, sub in (("HOME", "home"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"),
                     ("XDG_DATA_HOME", "data"), ("XDG_STATE_HOME", "state")):
        p = tmp / sub
        p.mkdir(parents=True, exist_ok=True)
        env[var] = str(p)
    state = Path(env["XDG_STATE_HOME"]) / app["home"]
    config = Path(env["XDG_CONFIG_HOME"]) / app["home"]
    state.mkdir(parents=True, exist_ok=True)
    config.mkdir(parents=True, exist_ok=True)
    # An app's own --check may need the secrets its real config carries (hvergelmir's DNA tokens in
    # .env): carry that config into the throwaway profile (mode-preserving, removed with the temp dir),
    # never point the check at the real directory it could write to.
    if real_config.is_dir():
        try:
            for dirpath, _dirnames, filenames in os.walk(real_config):
                rel = Path(dirpath).relative_to(real_config)
                (config / rel).mkdir(parents=True, exist_ok=True)
                for name in filenames:
                    src = Path(dirpath) / name
                    if src.is_file() and not src.is_symlink():
                        dst = config / rel / name
                        shutil.copy2(src, dst)
                        try:
                            os.chmod(dst, os.stat(src).st_mode & 0o777)
                        except OSError:
                            pass
        except OSError:
            pass
    env.update({"YMIR_APP_NAME": app["home"], "YMIR_APP_RELEASE": str(release),
                "YMIR_APP_STATE_DIR": str(state), "YMIR_APP_CONFIG_DIR": str(config),
                "YMIR_APPS_HOME": str(apps_home()), "YMIR_APP_PREFLIGHT": "1"})
    pin = Path(env.get("YMIR_RUNTIME_DIR") or Path(env["HOME"]) / "ymir-runtime")
    env.setdefault("YMIR_RUNTIME_DIR", str(pin if (pin / "bin").is_dir() else ROOT))
    return tmp, env


def classify_refusal(output: str) -> str:
    low = (output or "").lower()
    if "apparmor" in low:
        return "AppArmor"
    if any(k in low for k in ("gpu", "gles", "egl", "mesa", "opengl", "vulkan", "dri3")):
        return "GPU flags"
    if any(k in low for k in ("user namespace", "userns", "uid map", "unshare", "sandbox", "bwrap")):
        return "userns"
    if any(k in low for k in ("download", "electron-v", "install-electron", "runtime")):
        return "runtime download"
    return "launch"


def _probe(argv: list[str], env: dict, timeout: int = 30) -> tuple[int, str]:
    try:
        done = subprocess.run(argv, env=env, capture_output=True, text=True, timeout=timeout)
        return done.returncode, ((done.stderr or "") + (done.stdout or ""))
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 124 if isinstance(exc, subprocess.TimeoutExpired) else 126, str(exc)


def preflight(app: dict, release: Path | None = None) -> dict:
    """Start the app or its real runtime in a throwaway profile and name the first refusal."""
    base = {"app": app["id"], "state": "ok", "preflight": "ok", "refusal": "", "detail": ""}
    if app.get("status") == "archived":
        return {**base, "state": "skip", "preflight": "skip", "detail": "archived — never installed"}
    if app["contract"] < 1:
        return {**base, "state": "skip", "preflight": "skip", "detail": "in the Ymir tree (legacy)"}
    home = apps_home() / app["home"]
    if release is None:
        cur = home / "current"
        if not cur.is_symlink():
            if not default_here(app):
                return {**base, "state": "skip", "preflight": "skip",
                        "detail": "absent by choice on this seat — bin/apps/apps.sh install " + app["id"]}
            return {**base, "state": "absent", "preflight": "absent",
                    "detail": "not installed — bin/apps/apps.sh install " + app["id"]}
        release = cur.resolve()

    def fail(refusal: str, detail: str) -> dict:
        return {**base, "state": "refused", "preflight": "refused", "refusal": refusal,
                "detail": detail}

    tmp, env = _throwaway_env(app, release)
    try:
        if app.get("kind") == "electron":
            eb = find_electron_bin(release)
            if eb is None:
                eb = find_house_electron_bin()
            if eb is None:
                return fail("runtime download",
                            f"no Electron runtime under {release} (node_modules/electron/dist/electron) — "
                            "run install.sh or npm ci")
            if not seat_has_desk():
                return {**base, "detail": f"{eb.name} starts headless in a throwaway profile "
                                            "(no desk/window — the window's userns profile is skipped)"}
            if userns_restricted():
                problems = apparmor_problems(apparmor_seat())
                if problems:
                    out = render_apparmor_profile()
                    seat = apparmor_seat()
                    return fail("AppArmor",
                                "unprivileged user namespaces are refused and " + "; ".join(problems) +
                                f" — once: sudo cp {out} {seat} && sudo apparmor_parser -r {seat}")
            bw = Path(bwrap_bin())
            if bw.is_file() and os.access(bw, os.X_OK):
                rc, out = _probe([str(bw), "--ro-bind", "/", "/", "--dev", "/dev", "--", "true"], env, 15)
                if rc != 0:
                    return fail(classify_refusal(out), f"bwrap is refused in a throwaway profile: {out.strip()[:300]}")
            rc, out = _probe([str(eb), "--version"], env, 30)
            if rc != 0:
                return fail(classify_refusal(out), f"{eb.name} refused in a throwaway profile: {out.strip()[:300]}")
            return {**base, "detail": f"{eb.name} starts headless in a throwaway profile"}
        script = release / "install.sh"
        if script.is_file():
            done = sh(["bash", str(script), "--check"], cwd=release, env=env, timeout=300)
            if done.returncode != 0:
                out = (done.stderr or "") + (done.stdout or "")
                return fail(classify_refusal(out), f"{app['id']} check failed in a throwaway profile: {out.strip()[:300]}")
        return {**base, "detail": f"{app['id']} starts headless in a throwaway profile"}
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def units_of(release: Path) -> list[str]:
    y = release / "app.yaml"
    if not y.is_file():
        return []
    m = re.search(r"^units:\s*\[([^\]]*)\]", y.read_text(), re.M)
    return [u.strip().strip("\"'") for u in m.group(1).split(",") if u.strip()] if m else []


def runs_from(unit: str, home: Path) -> bool:
    """True only when the unit's own WorkingDirectory or ExecStart lies inside this app's home.

    A unit of the same name may still run the app from somewhere else (the in-tree copy in the pin,
    while the app's move has not landed on this machine); restarting THAT one on this app's update
    would touch a running service that this update did not change (found 2026-11-19, a fenced test
    restarted the live viewer)."""
    out = sh(["systemctl", "--user", "show", "-p", "WorkingDirectory", "-p", "ExecStart", unit], timeout=30)
    text = out.stdout
    for root in {str(home), str(home.resolve()) if home.exists() else str(home)}:
        if root and root in text:
            return True
    return False


def unit_seated(unit: str) -> bool:
    """True when this seat already carries the unit (a role owed it, and the units step wrote it)."""
    out = sh(["systemctl", "--user", "show", "-p", "FragmentPath", "--value", unit], timeout=30)
    return bool(out.stdout.strip())


def seat_units(app: dict, home: Path) -> str:
    """Move a Ymir-rendered unit onto this app's home, through Ymir's ONE unit renderer.

    Some apps' units are rendered by Ymir (tools/web/systemd/<unit>, `fleet-ensure.sh unit <program>`), and the
    renderer finds the app through the resolver. Installing the app does not, by itself, move a unit that was
    rendered while the app still lived in the tree: found 2026-11-19, `apps.sh install smidja` flipped the release
    and left smidja.service serving the pin's in-tree copy, which a pin without apps/smidja-factory would break.
    Only a unit this seat already carries is re-rendered (the role that owed it stays the judge), only one whose
    template Ymir ships, and never while the desk is in a call."""
    if in_call():
        return ""
    door = Path(os.environ.get("YMIR_UNIT_RENDER_DOOR") or ROOT / "bin" / "fleet" / "fleet-ensure.sh")
    if not door.is_file():
        return ""
    seated = []
    for unit in units_of(home / "current"):
        if not unit.endswith(".service") or not (ROOT / "tools" / "web" / "systemd" / unit).is_file():
            continue
        if not unit_seated(unit) or runs_from(unit, home):
            continue
        out = sh(["bash", str(door), "unit", unit.removesuffix(".service")], timeout=120)
        if out.returncode == 0:
            sh(["systemctl", "--user", "daemon-reload"], timeout=60)
            seated.append(unit)
    return ",".join(seated)


def restart(app: dict, home: Path) -> str:
    units = [u for u in units_of(home / "current") if runs_from(u, home)]
    if not units or in_call():
        return ""
    sh(["systemctl", "--user", "try-restart", *units], timeout=120)
    return ",".join(units)


def rollback(app: dict) -> dict:
    home = apps_home() / app["home"]
    prev = home / "previous"
    if not prev.is_symlink():
        raise Refusal(f"{app['id']} has no previous release to roll back to")
    if in_call():
        raise Refusal("the desk is in a call — no flip and no restart until it ends (desk law)")
    was = os.readlink(home / "current")
    flip(home / "current", Path(os.readlink(prev)))
    flip(prev, Path(was))
    (home / "candidate-ref").unlink(missing_ok=True)   # a rolled-back app is no longer on its candidate
    activate(app, home)
    return {"app": app["id"], "state": "rolled back", "detail": f"current {current_sha(home)} · previous {was.rsplit('/', 1)[-1]}"
            + (f" · restarted {restart(app, home)}" if units_of(home / 'current') else "")}


def remove(app: dict, yes: bool) -> dict:
    home = apps_home() / app["home"]
    if not home.is_dir():
        return {"app": app["id"], "state": "absent", "detail": str(home)}
    if not yes:
        raise Refusal(f"remove deletes {home} (releases and clone; never state or config)", "repeat with --yes")
    cur = home / "current"
    if (cur / "uninstall.sh").is_file():
        sh(["bash", str(cur / "uninstall.sh")], cwd=cur, env=app_env(app, cur.resolve()))
    guard_home(apps_home())
    shutil.rmtree(home)
    return {"app": app["id"], "state": "removed", "detail": f"{home} — state and config kept"}


def check(app: dict) -> dict:
    if app.get("status") == "archived" or app["contract"] < 1:
        r = row(app)
        return {"app": app["id"], "state": r["road"], "detail": "in Ymir's tree" if r["road"] == "legacy" else r["road"]}
    home = apps_home() / app["home"]
    cur = home / "current"
    if not cur.is_symlink():
        if not default_here(app):
            return {"app": app["id"], "state": "skip",
                    "detail": "absent by choice on this seat — bin/apps/apps.sh install " + app["id"]}
        return {"app": app["id"], "state": "absent", "detail": "bin/apps/apps.sh install " + app["id"]}
    out = sh(["bash", str(cur / "install.sh"), "--check"], cwd=cur, env=app_env(app, cur.resolve()), timeout=300)
    pend = (home / "pending-flip").read_text().strip() if (home / "pending-flip").exists() else ""
    return {"app": app["id"], "state": "green" if out.returncode == 0 else "red",
            "detail": f"current {current_sha(home)}" + (f" · {pend} built, waiting to flip" if pend else "")
            + ("" if out.returncode == 0 else f" · {(out.stderr or out.stdout).strip()[-200:]}")}


# ── the door ─────────────────────────────────────────────────────────────────

USAGE = """usage: apps.sh <verb> [<app>|--all] [--check] [--yes] [--json]
  list                      every app: kind, contract, road, current, previous
  install <app>|--all       clone into its own home and build its first release
  update  <app>|--all       fetch, build a release, check it, flip on green (desk law)
  update  <app> --ref <b>   the same at a candidate branch or commit (RULES/59); the app stays on it until it is merged
  check   [<app>|--all]     each installed app's own --check
  preflight [<app>|--all]   start in a throwaway profile; name the first refusal (userns, AppArmor, GPU flags, runtime download)
  apparmor                  render the one AppArmor profile for Electron and bwrap (--check: status only)
  walls                     can a shadow room be walled here? files room-walls.json for the Needs-you page
  rollback <app>            current <-> previous
  remove  <app> --yes       releases and clone; never state or config
  home                      where the apps home is"""


def main(argv: list[str]) -> int:
    argv = list(argv)
    ref = ""
    if "--ref" in argv:
        i = argv.index("--ref")
        ref = argv[i + 1] if i + 1 < len(argv) else ""
        del argv[i:i + 2]
        if not ref or ref.startswith("--"):
            print("apps.sh: --ref needs a branch or commit", file=sys.stderr)
            return 2
    as_json = "--json" in argv
    flags = {a for a in argv if a.startswith("--")}
    args = [a for a in argv if not a.startswith("--")]
    if ref and ("--all" in flags or args[:1] != ["update"]):
        print("apps.sh: --ref goes with `update <app>` only — one app, one candidate", file=sys.stderr)
        return 2
    if not args or args[0] in ("-h", "help"):
        print(USAGE)
        return 0 if args else 2
    verb, rest = args[0], args[1:]
    try:
        if verb == "list":
            code, rows = cmd_list(rest)
        elif verb == "home":
            code, rows = 0, [{"apps_home": str(apps_home())}]
        elif verb == "preflight":
            if "--all" in flags:
                pf_targets = registry()
            elif rest:
                pf_targets = [find(n) for n in rest]
            else:
                raise Refusal("preflight which app?", "name one, or --all")
            rows = [preflight(a) for a in pf_targets]
            code = 1 if any(r["state"] in ("red", "refused") for r in rows) else 0
        elif verb == "apparmor":
            rows = [apparmor_status(check_only="--check" in flags)]
            code = 1 if rows[0]["state"] in ("red", "refused") else 0
        elif verb == "walls":
            rows = [room_walls()]
            code = 1 if rows[0]["state"] == "unwalled" else 0
        elif verb in ("install", "update", "check", "rollback", "remove"):
            targets = registry() if ("--all" in flags or (verb == "check" and not rest)) else [find(n) for n in rest]
            if not targets:
                raise Refusal(f"{verb} which app?", "name one, or --all")
            sweeping = "--all" in flags
            fn = {"install": lambda a: install(a, "--check" in flags),
                  "update": lambda a: update(a, "--check" in flags, sweeping=sweeping, ref=ref),
                  "check": check, "rollback": rollback, "remove": lambda a: remove(a, "--yes" in flags)}[verb]
            rows = []
            for a in targets:
                try:
                    rows.append(fn(a))
                except Refusal as r:
                    rows.append({"app": a["id"], "state": "refused", "detail": r.reason + (f" — {r.help}" if r.help else "")})
            code = 1 if any(r["state"] in ("red", "refused") for r in rows) else 0
        else:
            raise Refusal(f"unknown verb {verb!r}", USAGE)
    except Refusal as r:
        rows, code = [{"refused": r.reason, "help": r.help}], 1
    if as_json:
        print(json.dumps(rows, indent=2))
    else:
        keys = list(dict.fromkeys(k for r in rows for k in r))
        print(f"apps[{len(rows)}]{{{','.join(keys)}}}:")
        for r in rows:
            print("  " + ",".join(json.dumps(str(r.get(k, "")), ensure_ascii=False) for k in keys))
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
