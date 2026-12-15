#!/usr/bin/env python3
"""project_copies.py — the fleet's project ledger: every copy of every project on every machine.

Behind `projects.sh scan|claim|release|where|disk|copies|clean|page|import|digest|held`.

The ledger is YAML in the home's registry shelf, beside the hand-kept projects.yaml:
  $YMIR_HOME/hodd/identity/project-copies/<machine>.yaml   machine-written: one file per machine, written only by
                                                            a scan of that machine (single writer, no merge fights)
  $YMIR_HOME/hodd/identity/project-copies.yaml              hand-kept policy: roots, archive drives, the day counts
Shapes: config/projects.schema.json, `$defs.copies_ledger` and `$defs.copies_policy`.

Laws this file keeps:
  - scan only reads repositories (no fetch, no checkout); it writes only the ledger.
  - a claimed copy, or one with unpushed commits, uncommitted files or stashes, is never deleted or moved.
  - a confidential project (RULES/15: `secrecy:` on its row, or a confidential visibility) is recorded by id and
    path only: no remote, no branch. It is never archived to a drive that is not approved for it.
  - a copy whose company is not in the registry is flagged `company-unknown` for the operator, never guessed.
  - clean is a dry run unless --apply; archive refuses a drive that would fall under the disk law.

Env: YMIR_HOME · YMIR_SEAT (this machine's name) · COPIES_ROOTS (path[:depth],… overrides the roots) ·
     COPIES_NO_SHIP=1 (write, do not ship) · COPIES_SSH (ssh) · COPIES_GH (gh) · PROJECTS_MIN_FREE_GB (40)
Exit: 0 ok · 1 refused (the reason is named) · 2 usage · 3 digest found something to say
"""
# card:
#   id: project-ledger
#   does: record every copy of every project on every machine (path, kind, branch, unpushed, dirty, size, maker, state) in the home's YAML registry, and claim, release, view and clean by it
#   when: which copies are pushed or safe to delete; where are all the clones of a project; disk per machine or company; claim a clone or worktree; clean a full disk
#   run: bin/records/projects.sh scan
#   effect: read, write, network
#   test: tests/test_project_ledger.sh
#   reason: projects_status.py reads one clone per project per seat and reap.sh one repository; nothing recorded every copy on every machine with its owner, so nobody could say what was safe to delete
# end card
from __future__ import annotations

import argparse
import datetime as dt
import fnmatch
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

try:
    import yaml
except ImportError:  # pragma: no cover
    sys.stderr.write("error: python3 has no yaml (pyyaml)\nhelp: install python-yaml\n")
    sys.exit(1)

ROOT = Path(__file__).resolve().parents[2]
VERSION = 1
BUILD_DIRS = ("target", "_build", "node_modules")
PRUNE = set(BUILD_DIRS) | {".git", "deps", ".venv", "venv", "__pycache__", ".next", ".pnpm-store", ".gradle",
                            ".mypy_cache", ".pytest_cache", ".tox", "site-packages", ".cargo", ".rustup", ".npm"}
SECRET_NAMES = (".env", ".env.*", "*.pem", "*.key", "id_rsa*", "id_ed25519*", "id_ecdsa*", "*.p12", "*.pfx",
                "*.kdbx", "*credential*", "*secret*", "*token*", "*.age", "*.gpg", ".npmrc", ".pypirc", ".netrc")
SECRET_OK = (".env.example", ".env.sample", ".env.template", "*.example")
SECRET_TEXT = re.compile(rb"-----BEGIN [A-Z ]*PRIVATE KEY-----|ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|"
                         rb"sk-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|xox[abpr]-[A-Za-z0-9-]{10,}|glpat-[A-Za-z0-9_-]{20}")
RESCUE_MAX_BYTES = 5 * 1024 * 1024
PUSH_SCAN_MAX_COMMITS = 500          # a rescue scans every commit it would push, up to this many; beyond it a person looks
CONFIDENTIAL_VIS = {"confidential", "nda", "vault", "secret", "nda-vault"}
DEFAULT_POLICY = {"idle_days": 21, "build_idle_days": 7, "rescue_quiet_hours": 24,
                  "min_free_gb": float(os.environ.get("PROJECTS_MIN_FREE_GB", "40")), "roots": {}, "archive": {}}


# ── small helpers ────────────────────────────────────────────────────────────
def now() -> dt.datetime:
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0)


def iso(t: float | dt.datetime | None) -> str | None:
    if t is None:
        return None
    if isinstance(t, (int, float)):
        t = dt.datetime.fromtimestamp(t, dt.timezone.utc).replace(microsecond=0)
    return t.isoformat().replace("+00:00", "Z")


def parse_iso(s) -> dt.datetime | None:
    if not s:
        return None
    if isinstance(s, dt.datetime):
        return s if s.tzinfo else s.replace(tzinfo=dt.timezone.utc)
    try:
        d = dt.datetime.fromisoformat(str(s).replace("Z", "+00:00"))
        return d if d.tzinfo else d.replace(tzinfo=dt.timezone.utc)
    except ValueError:
        return None


def days_since(s) -> float | None:
    d = parse_iso(s)
    return None if d is None else (now() - d).total_seconds() / 86400


def run(args: list[str], cwd: str | None = None, timeout: int = 60, inp: str | None = None,
        env: dict | None = None, stderr: bool = False) -> tuple[int, str]:
    try:
        e = dict(os.environ, GIT_OPTIONAL_LOCKS="0", **(env or {}))   # a scan never refreshes an index: it only reads
        r = subprocess.run(args, cwd=cwd, capture_output=True, text=True, timeout=timeout, input=inp, env=e)
        return r.returncode, (r.stderr if stderr else r.stdout)
    except (OSError, subprocess.TimeoutExpired):
        return 127, ""


def run_b(args: list[str], timeout: int = 60) -> tuple[int, bytes]:
    """run(), but binary: a blob's bytes are what a secret scan must read (`text=True` cannot decode every blob)."""
    try:
        r = subprocess.run(args, capture_output=True, timeout=timeout)
        return r.returncode, r.stdout
    except (OSError, subprocess.TimeoutExpired):
        return 127, b""


def git(path: str, *args: str, timeout: int = 60, env: dict | None = None) -> tuple[int, str]:
    return run(["git", "-C", path, *args], timeout=timeout, env=env)


def die(msg: str, hint: str = "", code: int = 1):
    sys.stderr.write(f"error: {msg}\n" + (f"help: {hint}\n" if hint else ""))
    sys.exit(code)


def home() -> Path:
    h = os.environ.get("YMIR_HOME")
    if not h:
        rc, out = run(["bash", "-c", f'. "{ROOT}/bin/vault/hoard-lib.sh" >/dev/null 2>&1; h=""; ymir_home_root h; printf %s "$h"'], timeout=10)
        h = out.strip()
    if not h:
        die("the home did not resolve", "set YMIR_HOME, or run bin/engine/ymir-install.sh")
    return Path(h).expanduser()


def this_machine() -> str:
    return (os.environ.get("YMIR_SEAT") or os.environ.get("YMIR_HOST")
            or socket.gethostname().split(".")[0]).lower()


def shelf() -> Path:
    return home() / "hodd" / "identity" / "project-copies"


def ledger_file(machine: str) -> Path:
    return shelf() / f"{machine}.yaml"


def load_yaml(p: Path) -> dict:
    try:
        return yaml.safe_load(p.read_text(encoding="utf-8")) or {}
    except (OSError, yaml.YAMLError):
        return {}


def policy() -> dict:
    pol = dict(DEFAULT_POLICY)
    pol.update(load_yaml(home() / "hodd" / "identity" / "project-copies.yaml"))
    return pol


def drive_for(pol: dict, machine: str) -> dict:
    d = (pol.get("archive") or {}).get(machine) or {}
    return d if isinstance(d, dict) else {"path": str(d)}


def load_ledger(machine: str) -> dict:
    doc = load_yaml(ledger_file(machine))
    doc.setdefault("copies", [])
    doc.setdefault("history", [])
    return doc


def all_ledgers() -> dict[str, dict]:
    out = {}
    if shelf().is_dir():
        for f in sorted(shelf().glob("*.yaml")):
            out[f.stem] = load_ledger(f.stem)
    return out


def save_ledger(machine: str, doc: dict) -> Path:
    f = ledger_file(machine)
    f.parent.mkdir(parents=True, exist_ok=True)
    doc["version"] = VERSION
    doc["machine"] = machine
    head = ("# The fleet's project ledger for one machine — MACHINE-WRITTEN by `projects.sh scan` (bin/records/\n"
            "# project_copies.py). Do not hand-edit: the next scan rewrites it. Claims: `projects.sh claim|release`.\n"
            "# Shape: config/projects.schema.json $defs.copies_ledger. Hand-kept policy: ../project-copies.yaml\n")
    text = head + yaml.safe_dump(doc, sort_keys=False, allow_unicode=True, width=120)
    try:
        from registry_guard import write_validated
        write_validated(f, text)
    except ImportError:
        tmp = f.with_suffix(".yaml.tmp")
        tmp.write_text(text, encoding="utf-8")
        os.replace(tmp, f)
    return f


def ship(msg: str, paths: list[Path]) -> str:
    if os.environ.get("COPIES_NO_SHIP") == "1":
        return "home: not shipped (COPIES_NO_SHIP=1)"
    h = home()
    sync = ROOT / "bin" / "vault" / "home-sync.sh"
    if not (h / ".git").exists() or not sync.is_file():
        return "home: not a git repo here — ledger written, nothing to ship"
    rel = [str(p.relative_to(h)) for p in paths]
    rc, _ = run(["bash", str(sync), "ship", msg, *rel], timeout=300)
    return "home: shipped" if rc == 0 else f"home: NOT shipped — run bin/vault/home-sync.sh ship \"{msg}\" {' '.join(rel)}"


def begin() -> None:
    if os.environ.get("COPIES_NO_SHIP") == "1":
        return
    sync = ROOT / "bin" / "vault" / "home-sync.sh"
    if (home() / ".git").exists() and sync.is_file():
        run(["bash", str(sync), "begin"], timeout=180)


# ── the registry ─────────────────────────────────────────────────────────────
def norm_remote(url: str) -> str:
    """git@github.com:o/r.git, https://user:tok@github.com/o/r → github.com/o/r (lower case, no credentials)."""
    u = (url or "").strip()
    if not u:
        return ""
    u = re.sub(r"^[a-z+]+://", "", u)
    u = re.sub(r"^[^@/]+@", "", u)
    u = u.replace(":", "/", 1) if re.match(r"^[^/]+:[^/]", u) and not re.match(r"^[^/]+:\d+/", u) else u
    u = re.sub(r":\d+/", "/", u)
    u = re.sub(r"\.git/?$", "", u).rstrip("/")
    return u.lower()


class Registry:
    def __init__(self):
        doc = load_yaml(home() / "hodd" / "identity" / "projects.yaml")
        self.rows = [p for p in (doc.get("projects") or []) if isinstance(p, dict) and p.get("id")]
        self.by_id = {str(p["id"]): p for p in self.rows}
        comp = load_yaml(home() / "hodd" / "identity" / "companies.yaml").get("companies") or []
        self.companies = {str(c.get("id")) for c in comp if isinstance(c, dict)} if isinstance(comp, list) else set(comp)
        self.by_slug: dict[str, list[dict]] = {}
        self.by_path: dict[str, dict] = {}
        for p in self.rows:
            for s in self.slugs(p):
                self.by_slug.setdefault(s, []).append(p)
            for v in list((p.get("clones") or {}).values()) + [p.get("local_clone"), p.get("path")]:
                if v and isinstance(v, str):
                    self.by_path[os.path.realpath(os.path.expanduser(v))] = p

    @staticmethod
    def slugs(p: dict) -> list[str]:
        out = []
        g = p.get("git") or {}
        if g.get("owner") and g.get("repo"):
            out.append(f"{g.get('host') or 'github.com'}/{g['owner']}/{g['repo']}".lower())
        if isinstance(p.get("remote"), str) and p["remote"]:
            out.append(norm_remote(p["remote"]))
        return out

    def match(self, path: str, remote: str) -> dict | None:
        p = self.by_path.get(os.path.realpath(path))
        if p:
            return p
        cands = self.by_slug.get(remote) or []
        return cands[0] if cands else None

    def resolve(self, ref: str) -> dict | None:
        if ref in self.by_id:
            return self.by_id[ref]
        cands = self.by_slug.get(norm_remote(ref)) or []
        return cands[0] if cands else None

    def company(self, p: dict | None) -> str:
        c = str((p or {}).get("company") or "").strip()
        return c if c else "unknown"

    @staticmethod
    def known_private(p: dict | None) -> bool:
        """True only when the forge was measured to keep the project's remote private (`handling.visibility`). Public,
        unmeasured or absent all read as NOT private: the rescue then names no machine and pushes no untracked file."""
        vis = (((p or {}).get("handling") or {}).get("visibility") or {})
        v = str(vis.get("value") if isinstance(vis, dict) else vis).strip().lower()
        return v in ("private", "internal")

    @staticmethod
    def confidential(p: dict | None) -> bool:
        if not p:
            return False
        sec = str(p.get("secrecy") or "").strip().lower()
        if sec and sec not in ("public", "none", "no"):
            return True
        vis = ((p.get("handling") or {}).get("visibility") or {})
        v = str(vis.get("value") if isinstance(vis, dict) else vis).strip().lower()
        return v in CONFIDENTIAL_VIS


# ── finding repositories ─────────────────────────────────────────────────────
def default_roots(machine: str, pol: dict, reg: Registry) -> list[tuple[str, int]]:
    env = os.environ.get("COPIES_ROOTS")
    if env:
        out = []
        for part in env.split(","):
            if part.strip():
                p, _, d = part.strip().partition(":")
                out.append((os.path.expanduser(p), int(d or 6)))
        return out
    h = str(Path.home())
    user = os.environ.get("USER") or Path.home().name
    roots = [(f"{h}/CodeP", 5), (f"{h}/work", 4), (f"{h}/.cache", 3), (f"{h}/.cloudroom-machines", 9),
             (f"{h}/.cloudroom", 8), ("/tmp", 3), (h, 1)]
    media = Path("/run/media") / user
    if media.is_dir():
        roots += [(str(m), 3) for m in media.iterdir()]
    drv = drive_for(pol, machine).get("path")
    if drv:
        roots.append((os.path.expanduser(drv), 3))
    for spec in (pol.get("roots") or {}).get(machine, []) + (pol.get("roots") or {}).get("*", []):
        p, _, d = str(spec).partition(":")
        roots.append((os.path.expanduser(p), int(d or 5)))
    for p in reg.rows:
        c = (p.get("clones") or {}).get(machine)
        if c:
            roots.append((os.path.expanduser(c), 0))
    return roots


def find_repos(roots: list[tuple[str, int]]) -> list[str]:
    found: set[str] = set()
    for root, depth in roots:
        root = os.path.realpath(root)
        if not os.path.isdir(root):
            continue
        base = root.count(os.sep)
        for cur, dirs, files in os.walk(root, followlinks=False):
            if ".git" in dirs or ".git" in files:
                found.add(cur)
            lvl = cur.count(os.sep) - base
            if lvl >= depth:
                dirs[:] = []
                continue
            dirs[:] = [d for d in dirs if d not in PRUNE and not os.path.islink(os.path.join(cur, d))]
    # linked worktrees live wherever their maker put them: ask every repository found
    for r in list(found):
        rc, out = git(r, "worktree", "list", "--porcelain", timeout=20)
        for line in out.splitlines():
            if line.startswith("worktree "):
                w = os.path.realpath(line[9:].strip())
                if os.path.isdir(w):
                    found.add(w)
    return sorted(found)


# ── inspecting one copy ──────────────────────────────────────────────────────
def du_mb(path: str, timeout: int = 900) -> int | None:
    rc, out = run(["du", "-sk", "-x", path], timeout=timeout)
    try:
        return int(out.split()[0]) // 1024 if out else None
    except (ValueError, IndexError):
        return None


def build_dirs(path: str, depth: int = 5) -> list[str]:
    out = []
    base = path.count(os.sep)
    for cur, dirs, files in os.walk(path):
        keep = []
        for d in dirs:
            full = os.path.join(cur, d)
            if d in BUILD_DIRS and not os.path.islink(full):
                if d != "target" or os.path.exists(os.path.join(cur, "Cargo.toml")) or os.path.isdir(os.path.join(full, "debug")) or os.path.isdir(os.path.join(full, "release")):
                    out.append(full)
                continue
            if d in PRUNE or os.path.isdir(os.path.join(full, ".git")) or os.path.isfile(os.path.join(full, ".git")):
                continue  # a nested repository is its own row
            keep.append(d)
        dirs[:] = keep if cur.count(os.sep) - base < depth else []
    return out


def last_touch(path: str, gitdir: str) -> float:
    ts = [0.0]
    for p in (path, os.path.join(gitdir, "index"), os.path.join(gitdir, "HEAD"), os.path.join(gitdir, "logs", "HEAD"),
              os.path.join(gitdir, "FETCH_HEAD")):
        try:
            ts.append(os.stat(p).st_mtime)
        except OSError:
            pass
    try:
        with os.scandir(path) as it:
            for e in it:
                if e.name in PRUNE:
                    continue
                try:
                    ts.append(e.stat(follow_symlinks=False).st_mtime)
                except OSError:
                    pass
    except OSError:
        pass
    return max(ts)


def made_by(path: str, branch: str, kind: str) -> str:
    m = re.search(r"\b(thr_[a-z0-9]{6,})", path)
    if m:
        return f"cloudroom:{m.group(1)}"
    m = re.search(r"/\.yggdrasil/([^/]+)", path)
    if m:
        return f"eindri:{m.group(1)}"
    if branch.startswith("eindri/") and kind != "primary":
        return f"eindri:{branch[7:]}"
    if kind == "primary":
        try:
            import pwd
            return "person:" + pwd.getpwuid(os.stat(path).st_uid).pw_name
        except (KeyError, OSError, ImportError):
            return "person"
    return "unknown"


def kind_of(path: str, gitpath: str, machine: str, pol: dict, reg: Registry, proj: dict | None) -> str:
    drv = drive_for(pol, machine).get("path")
    if drv and (path + "/").startswith(os.path.realpath(os.path.expanduser(drv)) + "/"):
        return "archive"
    if os.path.isfile(gitpath):
        try:
            g = open(gitpath).read()
        except OSError:
            g = ""
        if "/worktrees/" in g:
            return "worktree"
        if "/modules/" in g:
            return "submodule"
    if path.startswith("/run/media/") or path.startswith("/media/"):
        return "archive"
    if proj and os.path.realpath(os.path.expanduser(str((proj.get("clones") or {}).get(machine) or ""))) == path:
        return "primary"
    h = str(Path.home())
    rel = os.path.relpath(path, h)
    if not rel.startswith(".."):
        parts = rel.split(os.sep)
        if len(parts) == 1 and not parts[0].startswith("."):
            return "primary"
        if parts[0] == "CodeP":
            return "primary"
    return "scratch"


def linked_worktrees(path: str) -> list[dict]:
    """The worktrees linked to this repository, other than the copy itself (`git worktree list --porcelain`).

    Their `.git` is a file pointing into this repository, and their commits live in ITS object store — so removing the
    repository strands them and loses what they hold (judge, probe B)."""
    rc, out = git(path, "worktree", "list", "--porcelain", timeout=60)
    if rc != 0:
        return []
    rows: list[dict] = []
    cur: dict | None = None
    for line in out.splitlines():
        if line.startswith("worktree "):
            if cur:
                rows.append(cur)
            cur = {"path": line[len("worktree "):]}
        elif cur is None:
            continue
        elif line.startswith("HEAD "):
            cur["HEAD"] = line[len("HEAD "):]
        elif line.startswith("branch "):
            cur["branch"] = line[len("branch "):]
        elif line.strip() == "detached":
            cur["detached"] = True
        elif line.startswith(("locked", "prunable")):
            cur[line.split()[0]] = line.partition(" ")[2] or True
    if cur:
        rows.append(cur)
    here = os.path.realpath(path)
    return [w for w in rows if os.path.realpath(w.get("path") or "") != here]


def inspect(path: str, machine: str, pol: dict, reg: Registry, prev: dict | None, sizes: bool) -> dict | None:
    path = os.path.realpath(path)
    gitpath = os.path.join(path, ".git")
    rc, out = git(path, "rev-parse", "--absolute-git-dir", "--git-common-dir", "--show-toplevel", timeout=20)
    lines = out.splitlines()
    if rc != 0 or len(lines) < 3 or os.path.realpath(lines[2]) != path:
        return None
    gitdir = lines[0]
    rc, remote_url = git(path, "remote", "get-url", "origin", timeout=10)
    remote_url = remote_url.strip()
    if not remote_url:
        rc, rs = git(path, "remote", timeout=10)
        first = rs.split()[0] if rs.split() else ""
        if first:
            remote_url = git(path, "remote", "get-url", first, timeout=10)[1].strip()
    remote = norm_remote(remote_url)
    proj = reg.match(path, remote)
    kind = kind_of(path, gitpath, machine, pol, reg, proj)
    rc, br = git(path, "symbolic-ref", "-q", "--short", "HEAD", timeout=10)
    branch = br.strip() or "detached"
    head = git(path, "rev-parse", "--short=12", "HEAD", timeout=10)[1].strip()
    upstream = git(path, "rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{u}", timeout=10)[1].strip() or None
    ahead = behind = None
    if upstream:
        rc, lr = git(path, "rev-list", "--left-right", "--count", "@{u}...HEAD", timeout=30)
        if rc == 0 and len(lr.split()) == 2:
            behind, ahead = (int(x) for x in lr.split())
    has_remote_refs = bool(git(path, "for-each-ref", "--count=1", "refs/remotes", timeout=10)[1].strip())
    not_on_remotes = ["--not", "--remotes"] if has_remote_refs else []
    scope = ["HEAD"] if kind == "worktree" else ["HEAD", "--branches"]
    if head:
        unpushed = int(git(path, "rev-list", "--count", *scope, *not_on_remotes, timeout=60)[1].strip() or 0)
    else:
        unpushed = 0
    # A linked worktree's DETACHED HEAD is work of this repository, held in its object store: `--branches` cannot see it,
    # so the repository would be judged as holding nothing and deleted under it (judge, probe B).
    linked = [] if kind == "worktree" else linked_worktrees(path)
    for w in linked:
        if w.get("detached") and w.get("HEAD"):
            rc, n = git(path, "rev-list", "--count", w["HEAD"], *not_on_remotes, timeout=60)
            unpushed += int(n.strip() or 0) if rc == 0 else 0
    rc, st = git(path, "status", "--porcelain=v1", "--ignore-submodules=dirty", timeout=120)
    dirty = len([l for l in st.splitlines() if l.strip()]) if rc == 0 else None
    stashes = 0
    if kind != "worktree":
        stashes = len([l for l in git(path, "stash", "list", timeout=10)[1].splitlines() if l.strip()])
    last_commit = git(path, "log", "-1", "--format=%cI", timeout=10)[1].strip() or None
    touch = iso(last_touch(path, gitdir))
    base = ((proj or {}).get("git") or {}).get("default_branch")
    if not base:
        base = git(path, "symbolic-ref", "--short", "refs/remotes/origin/HEAD", timeout=10)[1].strip().split("/", 1)[-1] or ""
    landed = None
    if base and head and branch != base:
        ref = f"origin/{base}" if git(path, "rev-parse", "--verify", "-q", f"origin/{base}", timeout=10)[0] == 0 else ""
        if ref:
            if git(path, "merge-base", "--is-ancestor", "HEAD", ref, timeout=30)[0] == 0:
                landed = True
            else:
                rc, ch = git(path, "cherry", ref, "HEAD", timeout=60)
                landed = rc == 0 and all(l.startswith("-") for l in ch.splitlines() if l.strip())
    # sizes: reuse the last measure while nothing moved (a full du of 250 GB is not a scan's business every day)
    size = build_mb = None
    builds: list[dict] = []
    if prev and not sizes and prev.get("head") == head and prev.get("last_touch") == touch and prev.get("size_mb") is not None \
            and (days_since(prev.get("measured_at")) or 99) < 7:
        size, build_mb, builds, measured = prev.get("size_mb"), prev.get("build_mb"), prev.get("builds") or [], prev.get("measured_at")
    else:
        size = du_mb(path)
        for b in build_dirs(path):
            mb = du_mb(b, timeout=600) or 0
            builds.append({"path": os.path.relpath(b, path), "mb": mb})
        build_mb = sum(b["mb"] for b in builds)
        measured = iso(now())
    company = reg.company(proj)
    conf = reg.confidential(proj)
    row = {
        "path": path, "project": str(proj["id"]) if proj else None, "company": company,
        "realm": (proj or {}).get("realm"), "confidential": conf, "kind": kind,
        "remote": None if conf else (remote or None), "branch": None if conf else branch, "head": head or None,
        "upstream": None if conf else upstream, "ahead": ahead, "behind": behind, "unpushed": unpushed,
        "no_remote": not has_remote_refs and not remote, "dirty": dirty, "stashes": stashes,
        "landed": landed, "size_mb": size, "build_mb": build_mb, "builds": builds, "measured_at": measured,
        "last_commit": last_commit, "last_touch": touch, "made_by": made_by(path, branch, kind),
    }
    if linked:
        row["worktrees"] = [w["path"] for w in linked]
    if prev:
        for k in ("claim", "archived_from", "archived_at", "imported_from", "rescued", "held_back"):
            if prev.get(k):
                row[k] = prev[k]
        if (prev.get("claim") or {}).get("by"):
            row["made_by"] = prev.get("made_by") or row["made_by"]
        if prev.get("held_back") and not (row.get("dirty") or 0):
            row.pop("held_back", None)          # nothing is held back any more: the mark goes with the work
    judge(row, pol)
    return row


def judge(row: dict, pol: dict) -> None:
    flags = []
    if row.get("company") in (None, "", "unknown"):
        flags.append("company-unknown")
    if row.get("project") is None:
        flags.append("unregistered")
    if row.get("no_remote"):
        flags.append("no-remote")
    idle = days_since(row.get("last_touch"))
    row["idle_days"] = None if idle is None else round(idle, 1)
    kind = row.get("kind")
    if kind == "archive":
        state = "archived"
    elif (row.get("claim") or {}).get("by"):
        state = "claimed"
    elif (row.get("unpushed") or 0) > 0:
        state = "unpushed"
    elif (row.get("dirty") or 0) > 0 or (row.get("stashes") or 0) > 0:
        state = "dirty"
    elif kind in ("worktree", "scratch") and idle is not None and (
            (row.get("landed") and idle >= float(pol.get("rescue_quiet_hours", 24)) / 24)
            or (not row.get("no_remote") and idle >= pol["idle_days"])):
        state = "safe-to-delete"
        row["why"] = "landed on the default branch" if row.get("landed") else f"pushed, untouched {int(idle)} days"
    elif kind == "primary" and idle is not None and idle >= pol["idle_days"]:
        state = "idle"
    else:
        state = "active"
    row["state"] = state
    row["flags"] = flags


def mark_nested(rows: list[dict]) -> None:
    paths = sorted(r["path"] for r in rows)
    for r in rows:
        best = None
        for p in paths:
            if p != r["path"] and r["path"].startswith(p + "/") and (best is None or len(p) > len(best)):
                best = p
        if best:
            r["nested_in"] = best
        else:
            r.pop("nested_in", None)


def disk_of(paths: list[str], roles: list[str] | None = None) -> list[dict]:
    seen, out = set(), []
    for i, p in enumerate(paths):
        if not os.path.isdir(p):
            continue
        rc, o = run(["df", "-BM", "--output=target,avail,size", p], timeout=10)
        ls = o.splitlines()
        if len(ls) < 2:
            continue
        mnt, avail, size = ls[1].split()[:3]
        if mnt in seen:
            continue
        seen.add(mnt)
        a, s = int(avail.rstrip("M")) / 1024, int(size.rstrip("M")) / 1024
        out.append({"mount": mnt, "free_gb": round(a, 1), "size_gb": round(s, 1),
                    "used_pct": round(100 * (1 - a / s), 1) if s else None}
                   | ({"role": roles[i]} if roles and i < len(roles) else {}))
    return out


# ── scan ─────────────────────────────────────────────────────────────────────
def scan_local(machine: str, sizes: bool, only: list[str] | None = None) -> dict:
    pol, reg = policy(), Registry()
    doc = load_ledger(machine)
    prev = {r["path"]: r for r in doc["copies"] if r.get("path")}
    roots = default_roots(machine, pol, reg)
    paths = [os.path.realpath(p) for p in only] if only else find_repos(roots)
    rows, seen = [], set()
    for p in paths:
        r = inspect(p, machine, pol, reg, prev.get(p), sizes)
        if r:
            rows.append(r)
            seen.add(r["path"])
    drv = drive_for(pol, machine).get("path")
    drive_up = bool(drv) and os.path.isdir(os.path.expanduser(drv))
    for p, r in prev.items():
        if p in seen:
            continue
        if only:                                 # a one-path scan keeps every other row as it was
            rows.append(r)
            continue
        if r.get("kind") == "archive" and not os.path.exists(p):
            if not drive_up or (r.get("imported_from") and not os.path.exists(p)):
                r["mounted"] = False if not drive_up else r.get("mounted", True)
                rows.append(r)                    # the drive is away: the archive still exists
                continue
        if (r.get("claim") or {}).get("by"):
            r["state"], r["missing"] = "claimed", True
            rows.append(r)                        # a claim on a path not yet (or no longer) on disk stays visible
            continue
        if not os.path.exists(p):
            doc["history"].append({"at": iso(now()), "event": "gone", "path": p, "project": r.get("project")})
    mark_nested(rows)
    doc["copies"] = sorted(rows, key=lambda r: r["path"])
    doc["scanned_at"] = iso(now())
    doc["roots"] = [f"{p}:{d}" for p, d in roots if d > 0]
    doc["disk"] = disk_of([str(Path.home()), "/tmp"] + ([os.path.expanduser(drv)] if drive_up else []),
                          ["home", "tmp", "archive"])
    doc["min_free_gb"] = pol["min_free_gb"]
    return doc


def fleet_seats(here: str) -> list[tuple[str, str]]:
    try:
        hosts = json.loads((home() / "hodd" / "data" / "fleet.json").read_text()).get("hosts") or {}
    except (OSError, ValueError):
        return []
    out = []
    for name, h in hosts.items():
        if name == here or not isinstance(h, dict) or not h.get("user") or not h.get("tailnet"):
            continue
        out.append((name, f"{h['user']}@{h['tailnet']}" if h.get("state") != "dark" else ""))
    return out


def ssh_opts() -> list[str]:
    rc, out = run(["bash", "-c", f'. "{ROOT}/bin/fleet/road-lib.sh" && road_ssh_opts o && printf "%s\\n" "${{o[@]}}"'], timeout=15)
    return [l for l in out.splitlines() if l] or ["-o", "BatchMode=yes", "-o", "ConnectTimeout=6"]


REMOTE_CMD = ("bash -lc 'low() { if [ -x \"$1/bin/agents/build-nice.sh\" ]; then exec \"$1/bin/agents/build-nice.sh\" -- \"$1/bin/records/projects.sh\" scan --print {extra}; "
              "elif command -v ionice >/dev/null 2>&1; then exec nice -n 19 ionice -c3 \"$1/bin/records/projects.sh\" scan --print {extra}; "
              "else exec nice -n 19 \"$1/bin/records/projects.sh\" scan --print {extra}; fi; }; "
              "for d in ~/ymir-runtime ~/ymir; do [ -x \"$d/bin/records/projects.sh\" ] && "
              "grep -q project_copies \"$d/bin/records/projects.sh\" && low \"$d\"; done; "
              "echo no-ledger-scan >&2; exit 127'")


def remote_cmd(sizes: bool) -> str:
    # REMOTE_CMD holds literal shell braces (`low() { …; }`), so str.format() would read them as fields
    # and raise; the one placeholder is filled by replace(), and the test runs this same function.
    return REMOTE_CMD.replace("{extra}", "--sizes" if sizes else "")


def scan_remote(seat: str, target: str, sizes: bool) -> tuple[dict | None, str]:
    if not target:
        return None, "seat dark in the fleet registry"
    cmd = remote_cmd(sizes)
    ssh = os.environ.get("COPIES_SSH", "ssh")
    rc, out = run([ssh, *ssh_opts(), target, cmd], timeout=3600)
    if rc == 127:
        return None, "the seat's runtime has no ledger scan yet (update its pin)"
    if rc != 0:
        return None, "unreachable over the ring"
    try:
        doc = json.loads(out)
        return doc, "ok"
    except ValueError:
        return None, "the seat answered, but not with a ledger"


def cmd_scan(a) -> int:
    machine = this_machine()
    if a.print:
        print(json.dumps(scan_local(machine, a.sizes), default=str))
        return 0
    begin()
    written, report = [], []
    if a.path:
        doc = scan_local(machine, a.sizes, only=a.path)
        f = save_ledger(machine, doc)
        print(summary_line(machine, doc))
        print(ship(f"projects: ledger records {', '.join(os.path.basename(p) for p in a.path)}", [f]))
        return 0
    if not a.seat or machine in a.seat:
        doc = scan_local(machine, a.sizes)
        written.append(save_ledger(machine, doc))
        report.append(summary_line(machine, doc))
    if a.fleet or a.seat:
        for seat, target in fleet_seats(machine):
            if a.seat and seat not in a.seat:
                continue
            doc, why = scan_remote(seat, target, a.sizes)
            if doc is None:
                report.append(f"{seat}: not scanned — {why}")
                continue
            old = load_ledger(seat)
            doc["history"] = (old.get("history") or []) + [h for h in doc.get("history") or [] if h not in (old.get("history") or [])]
            written.append(save_ledger(seat, doc))
            report.append(summary_line(seat, doc))
    print("\n".join(report))
    if written and not a.no_ship:
        print(ship(f"projects: ledger scan {', '.join(p.stem for p in written)}", written))
    return 0


def summary_line(machine: str, doc: dict) -> str:
    rows = doc.get("copies") or []
    c = {}
    for r in rows:
        c[r["state"]] = c.get(r["state"], 0) + 1
    top = sum((r.get("size_mb") or 0) for r in rows if not r.get("nested_in") and r.get("kind") != "archive") / 1024
    free = min((d["free_gb"] for d in doc.get("disk") or [] if d.get("role") == "home" or d["mount"] in ("/", "/home")), default=None)
    unk = sum(1 for r in rows if "company-unknown" in (r.get("flags") or []))
    states = " ".join(f"{k}={v}" for k, v in sorted(c.items()))
    return (f"{machine}: {len(rows)} copies · {top:.1f} GB · free {free if free is not None else '?'} GB · {states}"
            + (f" · {unk} with no known company (for the operator)" if unk else ""))


# ── claim, release, held ─────────────────────────────────────────────────────
def find_row(doc: dict, path: str) -> dict | None:
    path = os.path.realpath(path)
    for r in doc["copies"]:
        if r.get("path") == path:
            return r
    return None


def cmd_claim(a) -> int:
    machine = this_machine()
    reg = Registry()
    proj = reg.resolve(a.ref)
    path = os.path.realpath(os.path.expanduser(a.path))
    begin()
    doc = load_ledger(machine)
    pol = policy()
    row = find_row(doc, path)
    if os.path.isdir(path):
        fresh = inspect(path, machine, pol, reg, row, False)
        if fresh is None:
            die(f"{path} is not the top of a git repository", "claim the clone or worktree's own folder")
        doc["copies"] = [r for r in doc["copies"] if r.get("path") != path] + [fresh]
        row = fresh
    elif row is None:
        row = {"path": path, "project": str(proj["id"]) if proj else None, "company": reg.company(proj),
               "realm": (proj or {}).get("realm"), "confidential": reg.confidential(proj), "kind": a.kind or "scratch",
               "missing": True, "flags": []}
        doc["copies"].append(row)
    held = (row.get("claim") or {}).get("by")
    if held and held != a.by:
        die(f"{path} is claimed by {held} since {row['claim'].get('at')}", "ask that holder, or claim another path")
    if proj and not row.get("project"):
        row["project"], row["company"], row["realm"] = str(proj["id"]), reg.company(proj), proj.get("realm")
        row["confidential"] = reg.confidential(proj)
    if not proj and not row.get("project"):
        row["requested"] = None if reg.confidential(None) else a.ref
    row["claim"] = {"by": a.by, "at": iso(now())} | ({"note": a.note} if a.note else {})
    row["made_by"] = a.by
    judge(row, pol)
    mark_nested(doc["copies"])
    doc["copies"].sort(key=lambda r: r["path"])
    doc["history"].append({"at": iso(now()), "event": "claimed", "path": path, "by": a.by, "project": row.get("project")})
    f = save_ledger(machine, doc)
    print(f"claimed {path} for {a.by} ({row.get('project') or 'unregistered'} · {row.get('company')})")
    if row.get("company") == "unknown":
        print("note: this copy's company is unknown — flagged for the operator, not guessed")
    print(ship(f"projects: claim {os.path.basename(path)} for {a.by}", [f]))
    return 0


def cmd_release(a) -> int:
    machine = this_machine()
    path = os.path.realpath(os.path.expanduser(a.path))
    begin()
    doc = load_ledger(machine)
    row = find_row(doc, path)
    if row is None or not (row.get("claim") or {}).get("by"):
        die(f"{path} holds no claim in the ledger of {machine}", "projects.sh where <id> shows the claims")
    if os.path.isdir(path):
        fresh = inspect(path, machine, policy(), Registry(), row, False)
        if fresh:
            if (fresh.get("unpushed") or 0) > 0 or (fresh.get("dirty") or 0) > 0 or (fresh.get("stashes") or 0) > 0:
                die(f"{path} still holds work: {fresh.get('unpushed')} unpushed commit(s), {fresh.get('dirty')} "
                    f"uncommitted file(s), {fresh.get('stashes')} stash(es)",
                    "commit and push it (a branch and a pull request), then release")
            row = fresh
    by = row["claim"]["by"]
    row.pop("claim", None)
    row.pop("missing", None)
    judge(row, policy())
    doc["copies"] = [r for r in doc["copies"] if r.get("path") != path] + ([row] if os.path.isdir(path) else [])
    doc["copies"].sort(key=lambda r: r["path"])
    doc["history"].append({"at": iso(now()), "event": "released", "path": path, "by": by, "project": row.get("project")})
    f = save_ledger(machine, doc)
    print(f"released {path} ({by}) — state now {row['state'] if os.path.isdir(path) else 'gone'}")
    print(ship(f"projects: release {os.path.basename(path)}", [f]))
    return 0


def held_reason(path: str) -> str:
    """Why a path must not be removed by any sweep ('' = the ledger does not hold it)."""
    path = os.path.realpath(path)
    doc = load_ledger(this_machine())
    r = find_row(doc, path)
    if not r:
        return ""
    if (r.get("claim") or {}).get("by"):
        return f"claimed by {r['claim']['by']}"
    return ""


def cmd_held(a) -> int:
    why = held_reason(a.path)
    if why:
        print(why)
        return 0
    return 1


# ── views ────────────────────────────────────────────────────────────────────
def visible(r: dict, a) -> bool:
    if getattr(a, "company", None) and r.get("company") != a.company:
        return False
    if getattr(a, "machine", None) and r.get("_machine") != a.machine:
        return False
    return True


def rows_all() -> list[dict]:
    out = []
    for m, doc in all_ledgers().items():
        for r in doc["copies"]:
            out.append(dict(r, _machine=m))
    return out


def fmt_row(r: dict) -> str:
    bits = [r["_machine"], r.get("kind", "?"), r.get("state", "?"), r["path"]]
    if not r.get("confidential") and r.get("branch"):
        bits.append(f"[{r['branch']}]")
    if r.get("unpushed"):
        bits.append(f"unpushed={r['unpushed']}")
    if r.get("dirty"):
        bits.append(f"dirty={r['dirty']}")
    if r.get("size_mb") is not None:
        bits.append(f"{r['size_mb'] / 1024:.1f}GB" + (f" (build {r['build_mb'] / 1024:.1f}GB)" if r.get("build_mb") else ""))
    if (r.get("claim") or {}).get("by"):
        bits.append(f"claim={r['claim']['by']}")
    elif r.get("made_by") and r.get("made_by") != "unknown":
        bits.append(f"by={r['made_by']}")
    if r.get("flags"):
        bits.append("flags=" + ",".join(r["flags"]))
    return "  " + " · ".join(bits)


def cmd_where(a) -> int:
    reg = Registry()
    p = reg.resolve(a.ref)
    pid = str(p["id"]) if p else None
    slug = norm_remote(a.ref)
    def named(r):  # an unregistered project: by its remote, or by its folder's name (here or where it came from)
        return r.get("remote") == slug or os.path.basename(r["path"]) == a.ref or \
            os.path.basename(str(r.get("archived_from") or "")) == a.ref
    rows = [r for r in rows_all() if (pid and r.get("project") == pid) or (not pid and named(r))]
    if a.json:
        print(json.dumps(rows, default=str, indent=1))
        return 0
    head = f"{pid or a.ref}" + (f" · {reg.company(p)}" if p else " · not in the registry")
    if p and reg.confidential(p):
        head += " · confidential (id and path only)"
    print(f"{head} — {len(rows)} cop{'y' if len(rows) == 1 else 'ies'}")
    for r in sorted(rows, key=lambda r: (r["_machine"], r["path"])):
        print(fmt_row(r))
    return 0 if rows else 1


def cmd_copies(a) -> int:
    rows = [r for r in rows_all() if visible(r, a) and (not a.state or r.get("state") == a.state)]
    if a.json:
        print(json.dumps(rows, default=str, indent=1))
        return 0
    by = {}
    for r in rows:
        by.setdefault(r.get("company") or "unknown", []).append(r)
    for comp in sorted(by):
        print(f"{comp} — {len(by[comp])} copies")
        for r in sorted(by[comp], key=lambda r: (r.get("project") or "~", r["_machine"], r["path"])):
            print(f"  {r.get('project') or '(unregistered)'}" + fmt_row(r)[1:])
    return 0


def cmd_disk(a) -> int:
    docs = all_ledgers()
    for m, doc in docs.items():
        if a.machine and m != a.machine:
            continue
        rows = [dict(r, _machine=m) for r in doc["copies"] if visible(dict(r, _machine=m), a)]
        top = [r for r in rows if not r.get("nested_in") and r.get("kind") != "archive"]
        total = sum(r.get("size_mb") or 0 for r in top) / 1024
        build = sum(r.get("build_mb") or 0 for r in top) / 1024
        law = doc.get("min_free_gb", DEFAULT_POLICY["min_free_gb"])
        disks = ", ".join(f"{d['mount']} {d['free_gb']} GB free of {d['size_gb']} ({d['used_pct']}% used)"
                          + (" UNDER THE DISK LAW" if d["free_gb"] < law and d.get("role") != "tmp" and d["mount"] != "/tmp" else "")
                          for d in doc.get("disk") or [])
        print(f"{m} · scanned {doc.get('scanned_at')} · copies {total:.1f} GB (build outputs {build:.1f} GB) · {disks}")
        comp = {}
        for r in top:
            comp[r.get("company") or "unknown"] = comp.get(r.get("company") or "unknown", 0) + (r.get("size_mb") or 0)
        print("  by company: " + ", ".join(f"{k} {v / 1024:.1f} GB" for k, v in sorted(comp.items(), key=lambda x: -x[1])))
        items = [(r.get("size_mb") or 0, f"{r.get('kind')} {r['path']} ({r.get('state')})") for r in top]
        for r in top:
            for b in r.get("builds") or []:
                items.append((b["mb"], f"build {os.path.join(r['path'], b['path'])}"))
        for mb, what in sorted(items, reverse=True)[:a.top]:
            print(f"  {mb / 1024:7.1f} GB  {what}")
    return 0


def cmd_page(a) -> int:
    docs = all_ledgers()
    L = ["# The fleet's project ledger", "",
         f"Machine-written by `projects.sh page` on {iso(now())}. The data is the YAML beside this page, one file per "
         "machine; the hand-kept settings are `../project-copies.yaml`. Confidential projects show their id and path only.", ""]
    L += ["## Machines", "", "| Machine | Scanned | Copies | Size (GB) | Build outputs (GB) | Free | Unpushed | Dirty | Safe to delete |",
          "|---|---|---|---|---|---|---|---|---|"]
    for m, doc in docs.items():
        rows = doc["copies"]
        top = [r for r in rows if not r.get("nested_in") and r.get("kind") != "archive"]
        free = ", ".join(f"{d['mount']} {d['free_gb']} GB" for d in doc.get("disk") or [])
        cnt = lambda s: sum(1 for r in rows if r.get("state") == s)
        L.append(f"| {m} | {doc.get('scanned_at')} | {len(rows)} | {sum(r.get('size_mb') or 0 for r in top) / 1024:.1f} | "
                 f"{sum(r.get('build_mb') or 0 for r in top) / 1024:.1f} | {free} | {cnt('unpushed')} | {cnt('dirty')} | {cnt('safe-to-delete')} |")
    allr = rows_all()
    by = {}
    for r in allr:
        by.setdefault(r.get("company") or "unknown", []).append(r)
    for comp in sorted(by, key=lambda c: (c == "unknown", c)):
        L += ["", f"## {comp}" + (" — company unknown, for the operator to place" if comp == "unknown" else ""), "",
              "| Project | Machine | Kind | State | Path | Branch | Unpushed | Dirty | GB | Last touch | Made by |",
              "|---|---|---|---|---|---|---|---|---|---|---|"]
        for r in sorted(by[comp], key=lambda r: (r.get("project") or "~", r["_machine"], r["path"])):
            conf = r.get("confidential")
            L.append("| " + " | ".join(str(x) for x in (
                (r.get("project") or "(unregistered)") + (" 🔒" if conf else ""), r["_machine"], r.get("kind"), r.get("state"),
                f"`{r['path']}`", "" if conf else (r.get("branch") or ""), r.get("unpushed") or 0, r.get("dirty") or 0,
                f"{(r.get('size_mb') or 0) / 1024:.1f}", (r.get("last_touch") or "")[:10],
                (r.get("claim") or {}).get("by") or r.get("made_by") or "")) + " |")
    out = shelf() / "LEDGER.md"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(L) + "\n", encoding="utf-8")
    print(f"wrote {out}")
    if a.ship:
        print(ship("projects: ledger page", [out]))
    return 0


def cmd_digest(a) -> int:
    """For the session head: say something only when work is unpushed or a disk is under the law."""
    m = this_machine()
    doc = load_ledger(m)
    if not doc.get("scanned_at"):
        return 0
    lines = []
    law = doc.get("min_free_gb", DEFAULT_POLICY["min_free_gb"])
    for d in doc.get("disk") or []:
        if d.get("role") != "tmp" and d["mount"] != "/tmp" and d["free_gb"] < law:
            lines.append(f"ledger: {m} {d['mount']} has {d['free_gb']} GB free — under the disk law ({law:g} GB): projects.sh clean")
    unp = [r for r in doc["copies"] if r.get("state") in ("unpushed", "dirty") and not (r.get("claim") or {}).get("by")
           and (r.get("idle_days") or 0) >= 1 and (r.get("rescued") or {}).get("at", "") < (r.get("last_touch") or "~")
           and r.get("project") and r.get("kind") not in ("archive", "submodule")]
    if unp:
        ex = ", ".join(r["path"] for r in sorted(unp, key=lambda r: -(r.get("idle_days") or 0))[:3])
        lines.append(f"ledger: {len(unp)} unclaimed cop{'y' if len(unp) == 1 else 'ies'} of registered projects on {m} hold unpushed or uncommitted work "
                     f"(oldest: {ex}) — projects.sh clean shows the rescue")
    unk = sum(1 for r in doc["copies"] if "company-unknown" in (r.get("flags") or []))
    if unk and lines:
        lines.append(f"ledger: {unk} copies have no known company — for the operator to place")
    if (days_since(doc.get("scanned_at")) or 0) > 2:
        lines.append(f"ledger: {m} was last scanned {doc.get('scanned_at')} — projects.sh scan")
    if lines:
        print("\n".join(lines))
        return 3
    return 0


# ── import (a clean-up worker's manifest) ────────────────────────────────────
def read_source(src: str) -> str:
    m = re.match(r"^([A-Za-z0-9_.-]+):(/.*)$", src)
    if m and not os.path.exists(src):
        seat, path = m.groups()
        target = dict(fleet_seats(this_machine())).get(seat) or seat
        rc, out = run([os.environ.get("COPIES_SSH", "ssh"), *ssh_opts(), target, f"cat {shlex_quote(path)}"], timeout=120)
        if rc != 0:
            die(f"could not read {path} on {seat}", "is the seat up and the drive mounted?")
        return out
    try:
        return open(src, encoding="utf-8").read()
    except OSError as e:
        die(f"cannot read {src}: {e}")


def shlex_quote(s: str) -> str:
    import shlex
    return shlex.quote(s)


def confidential_trim(d: dict) -> None:
    """A confidential project is kept by id and path only (RULES/15): no remote, no branch, no pull request, and no
    reason that would name any of them. `pr` and `merged` arrived with the clean-up manifest's columns, and a PR url
    carries the repository the id is meant to hide."""
    for k in ("repo", "branch", "reason", "why", "pr", "merged"):
        d.pop(k, None)


def _archive_row(path, reg, pol, src, machine, **kw) -> dict:
    remote = kw.pop("remote", "") or ""
    proj = reg.match("", remote)
    conf = reg.confidential(proj)
    branch = kw.pop("branch", None)
    row = {"path": path, "project": str(proj["id"]) if proj else None, "company": reg.company(proj),
           "realm": (proj or {}).get("realm"), "confidential": conf, "kind": "archive",
           "remote": None if conf else (remote or None), "branch": None if conf or branch in ("", "-") else branch,
           "imported_from": src, "made_by": f"cleanup:{machine}"}
    row.update(kw)
    if conf:
        confidential_trim(row)
    judge(row, pol)
    return row


def cmd_import(a) -> int:
    """A clean-up worker's manifests. History events go to --machine's ledger (where the work happened); archive rows
    go to --archive-on's (the machine whose drive now holds them; default: --machine)."""
    machine = a.machine or this_machine()
    arch_m = a.archive_on or machine
    reg = Registry()
    begin()
    hist = load_ledger(machine)
    arch = hist if arch_m == machine else load_ledger(arch_m)
    pol = policy()
    arch["copies"] = [r for r in arch["copies"] if str(r.get("path", "")).startswith("/")]   # a path is absolute, always
    have = {r["path"]: r for r in arch["copies"]}
    added = updated = events = 0

    def put(row):
        nonlocal added, updated
        old = have.get(row["path"])
        if old is None:
            arch["copies"].append(row)
            have[row["path"]] = row
            added += 1
        else:
            old.update(row)
            updated += 1

    def event(ev):
        nonlocal events
        if ev not in hist["history"]:
            hist["history"].append(ev)
            events += 1

    for src in a.files:
        text = read_source(src)
        lines = text.splitlines()
        if not lines:
            continue
        hdr = [h.strip().lower() for h in lines[0].split("\t")]
        srcdir = os.path.dirname(src.split(":", 1)[-1] if re.match(r"^[A-Za-z0-9_.-]+:/", src) else src)
        if "moved_at" in hdr and "name" in hdr:            # a CodeP archive manifest
            for ln in lines[1:]:
                if not ln.strip():
                    continue
                v = dict(zip(hdr, ln.split("\t")))
                name = v.get("name", "")
                host, _, base = name.rpartition(":") if re.match(r"^[a-z0-9-]+:", name) else ("", "", name)
                origin = f"{host}:~/CodeP/{base}" if host else f"~/CodeP/{base}"
                went = (v.get("went_to") or "").strip()
                pushed = v.get("pushed", "")
                m = re.search(r"no\((\d+)", pushed)
                remote = norm_remote(v.get("remote", "")) if v.get("remote") not in (None, "", "none", "-") else ""
                extra = {k: v[k] for k in ("pr", "merged") if v.get(k) and v[k] != "-"}
                if went and not went.startswith("/"):        # not moved: deleted because GitHub holds all of it
                    proj = reg.match("", remote)
                    ev = {"at": v.get("moved_at"), "event": "deleted", "path": origin, "why": went,
                          "project": str(proj["id"]) if proj else None, "imported_from": src} | extra
                    if reg.confidential(proj):
                        confidential_trim(ev)
                    event(ev)
                    continue
                path = went or os.path.join(srcdir, base)
                row = _archive_row(path, reg, pol, src, machine, remote=remote, branch=v.get("branch"),
                                   unpushed=int(m.group(1)) if m else 0, no_remote=pushed in ("no-remote", "no-git"),
                                   dirty=int(v["dirty_files"]) if (v.get("dirty_files") or "").isdigit() else None,
                                   size_mb=size_mb_of(v.get("size", "")),
                                   last_commit=None if v.get("last_commit") in (None, "", "-", "no-git") else v["last_commit"],
                                   archived_at=v.get("moved_at") or None, archived_from=origin,
                                   verified=v.get("verified") or None, **extra)
                if pushed == "no-git":
                    row["no_git"] = True
                put(row)
        elif "action" in hdr and "path" in hdr:             # a removal/move log
            last = None
            for ln in lines[1:]:
                if not ln.strip():
                    continue
                if ln.lstrip().startswith("->"):             # the destination on its own line
                    if last is not None:
                        last["dest"] = ln.split("->", 1)[1].strip()
                        _moved(last, reg, pol, src, machine, put, tree=True)   # that log keeps the copy in <dest>/tree
                    continue
                v = dict(zip(hdr, ln.split("\t")))
                ev = {"at": v.get("when"), "event": v.get("action"), "path": v.get("path"), "imported_from": src}
                for k in ("size", "repo", "branch", "reason"):
                    if v.get(k) and v[k] != "-":
                        ev[k] = v[k]
                mm = re.search(r"\s->\s(/\S+)", v.get("reason", ""))
                if mm:                                        # the destination inline in the reason
                    ev["dest"] = mm.group(1)
                remote = norm_remote("github.com/" + v["repo"]) if v.get("repo") not in (None, "", "-") else ""
                proj = reg.match(v.get("path", ""), remote)
                ev["project"] = str(proj["id"]) if proj else None
                if reg.confidential(proj):
                    confidential_trim(ev)
                event(ev)
                last = ev
                if mm and v.get("action") == "moved":
                    _moved(ev, reg, pol, src, machine, put, tree=False)
        else:
            die(f"{src}: an unknown manifest (header: {lines[0][:80]})", "the importer reads the CodeP MANIFEST.tsv and the clean-up log.tsv")
    written = []
    for m_, d in ({machine: hist, arch_m: arch}).items():
        mark_nested(d["copies"])
        d["copies"].sort(key=lambda r: r["path"])
        written.append(save_ledger(m_, d))
    print(f"imported: {added} archive copies added and {updated} updated in {arch_m}; {events} history events in {machine}")
    print(ship(f"projects: import clean-up manifest ({machine}{', archive on ' + arch_m if arch_m != machine else ''})", written))
    return 0


def _moved(ev: dict, reg, pol, src, machine, put, tree: bool) -> None:
    dest = ev.get("dest") or ""
    tree = os.path.join(dest, "tree") if tree else dest
    remote = norm_remote("github.com/" + ev["repo"]) if ev.get("repo") else ""
    put(_archive_row(tree, reg, pol, src, machine, remote=remote, branch=ev.get("branch"), unpushed=0, dirty=None,
                     size_mb=size_mb_of(ev.get("size", "")), archived_at=ev.get("at"), archived_from=ev.get("path")))


def size_mb_of(s: str) -> int | None:
    m = re.match(r"^\s*([\d.]+)\s*([KMGT]?)i?B?\s*$", s or "", re.I)
    if not m:
        return None
    n, u = float(m.group(1)), m.group(2).upper()
    return int(n * {"": 1 / 1048576, "K": 1 / 1024, "M": 1, "G": 1024, "T": 1048576}[u])


# ── clean ────────────────────────────────────────────────────────────────────
def secret_name(f: str) -> bool:
    b = os.path.basename(f)
    if any(fnmatch.fnmatch(b, p) for p in SECRET_OK):
        return False
    return any(fnmatch.fnmatch(b.lower(), p) for p in SECRET_NAMES)


def rescue_files(path: str, untracked: bool = True) -> tuple[list[str], list[str]]:
    """Files of the uncommitted work that may be committed, and those held back (secrets, big files, and untracked
    files when `untracked` is False: a remote not known to be private gets only changes to files git already tracks)."""
    rc, out = git(path, "status", "--porcelain=v1", "-z", "-uall", timeout=120)
    take, skip = [], []
    ents = out.split("\0")
    i = 0
    while i < len(ents):
        e = ents[i]
        i += 1
        if len(e) < 4:
            continue
        st, f = e[:2], e[3:]
        if st[0] in "RC":
            i += 1                                    # the old name follows a rename
        full = os.path.join(path, f)
        if secret_name(f):
            skip.append(f"{f} (secret-shaped name)")
            continue
        if st == "??" and not untracked:
            skip.append(f"{f} (untracked; the remote is not known private)")
            continue
        if os.path.isfile(full):
            try:
                if os.path.getsize(full) > RESCUE_MAX_BYTES:
                    skip.append(f"{f} (over 5 MB)")
                    continue
                with open(full, "rb") as fh:
                    if SECRET_TEXT.search(fh.read()):
                        skip.append(f"{f} (holds a secret-shaped string)")
                        continue
            except OSError:
                skip.append(f"{f} (unreadable)")
                continue
        take.append(f)
    return take, skip


def gh_slug(remote: str | None) -> str:
    if remote and remote.startswith("github.com/"):
        return remote[len("github.com/"):]
    return ""


def push_remote(path: str, proj: dict | None) -> tuple[str, str]:
    """The remote a rescue may push to, and its URL: the one that names the project's registered remote.

    It is never merely the first name `git remote` prints — that list is alphabetical, so a `fork` sorts before `origin`
    and the rescue went to the fork (judge, probe A). No registered match means no push at all: the copy is kept and
    the reason is named."""
    rc, out = git(path, "remote", "-v", timeout=10)
    urls: dict[str, str] = {}
    for line in out.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[0] not in urls:
            urls[parts[0]] = parts[1]
    if not urls:
        return "", ""
    wanted = set(Registry.slugs(proj)) if proj else set()
    if wanted:
        hit = sorted(n for n, u in urls.items() if norm_remote(u) in wanted)
        if hit:
            name = "origin" if "origin" in hit else hit[0]
            return name, urls[name]
        return "", ""
    if "origin" in urls:
        return "origin", urls["origin"]
    if len(urls) == 1:
        name = next(iter(urls))
        return name, urls[name]
    return "", ""


def commit_offenders(path: str, ref: str) -> list[str]:
    """What one commit adds that must never be pushed: a secret-shaped name, a secret-shaped string, a blob over 5 MB."""
    rc, out = git(path, "diff-tree", "--no-commit-id", "-m", "--root", "-r", "--name-only", "--diff-filter=d", "-z",
                  ref, timeout=120)
    if rc != 0:
        return []
    short = ref[:8]
    bad: list[str] = []
    for f in out.split("\0"):
        if not f:
            continue
        if secret_name(f):
            bad.append(f"{f} (secret-shaped name, in {short})")
            continue
        rc, size = git(path, "cat-file", "-s", f"{ref}:{f}", timeout=30)
        try:
            n = int(size.strip())
        except ValueError:
            continue                     # a submodule or a path this commit deletes: no blob to read
        if n > RESCUE_MAX_BYTES:
            bad.append(f"{f} (over 5 MB, in {short})")
            continue
        rc, blob = run_b(["git", "-C", path, "cat-file", "blob", f"{ref}:{f}"], timeout=60)
        if rc == 0 and SECRET_TEXT.search(blob):
            bad.append(f"{f} (holds a secret-shaped string, in {short})")
    return bad


def push_scan(path: str, refs: list[str], out: list[str]) -> bool:
    """True when every commit those refs would carry past the remotes is clean of a secret or a big file.

    The rescue pushes COMMITTED work as well as the uncommitted files `rescue_files()` already judges, so the scan runs
    over the commits themselves — otherwise a committed `.env` holding a token reaches the remote (judge, probe A)."""
    rc, listed = git(path, "rev-list", *refs, "--not", "--remotes", timeout=600)
    if rc != 0:
        out.append("  REFUSED: the commits a push would carry could not be listed; nothing was pushed and the copy is kept")
        return False
    shas = [s for s in listed.split() if s]
    if len(shas) > PUSH_SCAN_MAX_COMMITS:
        out.append(f"  REFUSED: {len(shas)} commit(s) are on no remote, more than the scan's {PUSH_SCAN_MAX_COMMITS}; "
                   f"a person must look before they are pushed; nothing was pushed and the copy is kept")
        return False
    for c in shas:
        bad = commit_offenders(path, c)
        if bad:
            out.append(f"  REFUSED to push committed work holding a secret or a big file: {', '.join(bad[:5])}"
                       + (" …" if len(bad) > 5 else "") + "; nothing was pushed and the copy is kept")
            return False
    return True


def commits_on_no_remote(path: str, ref: str) -> int:
    """How many commits `ref` carries that no remote already holds. Zero means a push of it would only mint a branch
    equal to what the remote has: a rescue that carries nothing (judge of #1148)."""
    rc, n = git(path, "rev-list", "--count", ref, "--not", "--remotes", timeout=300)
    try:
        return int(n.strip()) if rc == 0 else 0
    except ValueError:
        return 0


def rescue(r: dict, machine: str, reg: Registry, apply: bool, out: list[str]) -> bool:
    """Commit a copy's work onto a cleanup branch WITHOUT touching it: a temporary index, `commit-tree`, and a push of
    that commit. The copy's working tree, index and current branch stay exactly as they were.

    A copy that carries nothing — every file held back, every commit already on a remote — is not pushed at all: no
    cleanup branch equal to the remote's own tip, no pull request asked for, and no rescued mark. The work then stays
    named in the digest and in the next clean's plan, because it lives only on disk (judge of #1148)."""
    path = r["path"]
    date = now().strftime("%Y-%m-%d")
    proj = reg.by_id.get(r.get("project") or "")
    # A remote not measured private may be public: the branch, the commit, the PR's title and body name no machine
    # (RULES/04), and untracked files stay on disk; only changes to tracked files are carried (judge of #1157).
    private = reg.known_private(proj)
    where = machine if private else "a fleet machine"
    take, skip = rescue_files(path, untracked=private) if (r.get("dirty") or 0) else ([], [])
    rule = str((proj or {}).get("delivery") or "operator-merges")
    remote_name, remote_url = push_remote(path, proj)
    if not remote_name:
        remotes = ", ".join(git(path, "remote", timeout=10)[1].split()) or "none"
        out.append(f"keep    {path} — its remotes ({remotes}) do not name the project's registered remote; "
                   f"a fork is never pushed to, so a person must say where the work goes")
        return False
    if (r.get("stashes") or 0):
        out.append(f"note    {path} — {r['stashes']} stash(es) are not pushed by the rescue; it stays kept")
    head = git(path, "rev-parse", "HEAD", timeout=10)[1].strip()
    # What a push would really carry: the files it may commit, the commits of HEAD no remote holds, and — for a
    # repository, not a worktree — the other local branches with commits on no remote.
    ahead = commits_on_no_remote(path, head) if head else 0
    cur = git(path, "symbolic-ref", "-q", "--short", "HEAD", timeout=10)[1].strip()
    others = [] if r.get("kind") == "worktree" else [
        b for b in git(path, "for-each-ref", "--format=%(refname:short)", "refs/heads", timeout=10)[1].split()
        if b != cur and not b.startswith("cleanup/") and commits_on_no_remote(path, b) > 0]
    if not take and not ahead and not others:
        held = ", ".join(skip[:5]) + (" …" if len(skip) > 5 else "")
        out.append(f"keep    {path} — nothing to carry"
                   + (f": {held} stays on disk" if skip else " (no uncommitted file, no unpushed commit)")
                   + "; nothing was pushed and no rescue is recorded, so the digest keeps naming it")
        if skip:
            r["held_back"] = {"at": iso(now()), "count": len(skip), "files": skip[:5]}
        return False
    branch = f"cleanup/{date}-{machine}" if private else f"cleanup/{date}"
    plan = (f"rescue  {path} → {branch}[-<name>]: {len(take)} file(s), {ahead} unpushed commit(s)"
            + (f" and {len(others)} other branch(es)" if others else "") + f", PR (merge: {rule})")
    if skip:
        plan += f"; held back: {', '.join(skip[:5])}{' …' if len(skip) > 5 else ''}"
    out.append(plan if apply else "would " + plan)
    if not apply:
        return True
    taken = set(git(path, "ls-remote", "--heads", remote_name, f"refs/heads/{branch}*", timeout=60)[1].split()[1::2])
    taken |= {f"refs/heads/{b}" for b in git(path, "for-each-ref", "--format=%(refname:short)", "refs/heads/cleanup", timeout=10)[1].split()}
    if f"refs/heads/{branch}" in taken:
        base_name = f"{branch}-{re.sub(r'[^A-Za-z0-9._-]', '-', os.path.basename(path))}"
        branch, n = base_name, 2
        while f"refs/heads/{branch}" in taken:
            branch, n = f"{base_name}-{n}", n + 1
    sha, rescued_sha, pushed = head, "", []
    if take or ahead:
        # A commit over a temporary index only when there are files to take: `git add -A --` with NO paths stages the
        # whole working tree, held-back files included (judge of #1148, round 5). With only unpushed commits, HEAD is
        # pushed as it is.
        if take:
            import tempfile
            fd, idx = tempfile.mkstemp(prefix="ledger-rescue-index.")
            os.close(fd)
            os.unlink(idx)
            env = {"GIT_INDEX_FILE": idx}
            try:
                ok = (not head or git(path, "read-tree", head, env=env)[0] == 0) and \
                     git(path, "add", "-A", "--", *take, env=env, timeout=300)[0] == 0
                tree = git(path, "write-tree", env=env)[1].strip() if ok else ""
                args = ["commit-tree", tree, "-m", f"cleanup: rescue uncommitted work from {where} ({date})"]
                if head:
                    args[2:2] = ["-p", head]
                sha = git(path, *args, timeout=60)[1].strip() if tree else ""
            finally:
                if os.path.exists(idx):
                    os.unlink(idx)
        if not sha:
            out.append(f"  FAILED to build the rescue commit in {path}; nothing changed, it is kept")
            return False
        if not push_scan(path, [sha], out):
            return False
        rc, err = run(["git", "-C", path, "push", "-q", remote_name, f"{sha}:refs/heads/{branch}"], timeout=300,
                      stderr=True)
        if rc != 0:
            out.append(f"  PUSH REFUSED for {path} → {branch}: {(err.strip().splitlines() or ['?'])[-1][:200]}; nothing was deleted")
            return False
        out.append(f"  pushed {sha[:12]} → {branch}")
        rescued_sha, pushed = sha, [branch]
    # other local branches with commits on no remote: pushed under cleanup/, never onto their own names
    for b in others:
        tgt = f"{branch}-{re.sub(r'[^A-Za-z0-9._-]', '-', b)}"
        if not push_scan(path, [f"refs/heads/{b}"], out):
            out.append(f"  NOT pushed {b} → {tgt}")
            continue
        ok = run(["git", "-C", path, "push", "-q", remote_name, f"refs/heads/{b}:refs/heads/{tgt}"], timeout=300)[0] == 0
        out.append(f"  {'pushed' if ok else 'FAILED to push'} {b} → {tgt}")
        if ok:
            pushed.append(tgt)
    rem = norm_remote(remote_url)
    slug = gh_slug(rem)
    pr = ""
    if slug and rescued_sha:
        base = ((proj or {}).get("git") or {}).get("default_branch") or "main"
        body = (f"Work found on {where} by the fleet's project ledger clean-up (`projects.sh clean`), committed and pushed "
                f"so it is not lost. The copy on disk was not changed. Unpushed commits: {r.get('unpushed') or 0}; files "
                f"committed: {len(take)}; held back: {len(skip)} (secret-shaped or over 5 MB, left on disk). The merge "
                f"follows this project's delivery rule: {rule}.")
        gh = os.environ.get("COPIES_GH", "gh")
        rc, url = run([gh, "pr", "create", "--repo", slug, "--head", branch, "--base", base,
                       "--title", f"cleanup: rescued work from {where} ({date})", "--body", body], timeout=120)
        pr = url.strip().splitlines()[-1] if url.strip() else ""
        out.append(f"  PR {pr or '(gh did not open one for ' + slug + ')'}")
    # The rescued mark says this copy's own work is on a remote. Other branches carried alone leave the copy's work on
    # disk, so they are named and the copy keeps appearing in the digest and the next clean's plan.
    if rescued_sha:
        r["rescued"] = {"branch": branch, "sha": rescued_sha[:12], "at": iso(now())} | ({"pr": pr} if pr else {})
    if skip:
        r["held_back"] = {"at": iso(now()), "count": len(skip), "files": skip[:5]}
    return True


def keep_worktrees(path: str, out: list[str], verb: str) -> bool:
    """True when it is safe to take this repository away: nothing else hangs on it.

    A linked worktree's `.git` is a pointer into this repository and its commits live in ITS object store, so removing
    the repository strands the worktree and loses what it holds (judge, probe B). Every rmtree of a repository asks
    this first — remove_copy and archive_copy both."""
    linked = linked_worktrees(path)
    if not linked:
        return True
    out.append(f"  KEPT {path} — {len(linked)} linked worktree(s) hang on it ({linked[0]['path']}"
               + (" …" if len(linked) > 1 else "") + f"); {verb} would strand their work")
    return False


def remove_copy(r: dict, out: list[str]) -> bool:
    path = r["path"]
    if r.get("kind") == "worktree":
        rc, common = git(path, "rev-parse", "--path-format=absolute", "--git-common-dir", timeout=10)
        main = os.path.dirname(common.strip()) if rc == 0 else ""
        br = r.get("branch")
        if not main or git(main, "worktree", "remove", path, timeout=300)[0] != 0:
            out.append(f"  FAILED to remove the worktree {path} (git refused; it is kept)")
            return False
        if br and br != "detached":
            git(main, "branch", "-d", br, timeout=30)      # -d, never -D: an unmerged branch stays
        return True
    if not keep_worktrees(path, out, "deleting it"):
        return False
    shutil.rmtree(path)
    return True


def archive_copy(r: dict, drive: dict, machine: str, out: list[str]) -> str | None:
    src = r["path"]
    root = os.path.expanduser(drive["path"])
    rel = os.path.relpath(src, str(Path.home()))
    dest = os.path.join(root, machine, rel if not rel.startswith("..") else src.lstrip("/"))
    if os.path.exists(dest):
        out.append(f"  FAILED: {dest} already exists; {src} is kept")
        return None
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    ex = [f"--exclude=/{b}" for b in ()]  # build outputs are cleared before the move; nothing else is left out
    if run(["rsync", "-a", "--hard-links", *ex, src + "/", dest + "/"], timeout=7200)[0] != 0:
        out.append(f"  FAILED to copy {src} to {dest}; the source is kept")
        return None
    rc, diff = run(["rsync", "-a", "-c", "-n", "--delete", "--itemize-changes", src + "/", dest + "/"], timeout=7200)
    if rc != 0 or diff.strip():
        out.append(f"  FAILED to verify {dest} against {src} (checksums differ); the source is kept")
        return None
    if git(dest, "rev-parse", "HEAD", timeout=30)[1].strip() != git(src, "rev-parse", "HEAD", timeout=30)[1].strip():
        out.append(f"  FAILED: the copy's HEAD differs at {dest}; the source is kept")
        return None
    if not keep_worktrees(src, out, "archiving it"):
        return None
    shutil.rmtree(src)
    return dest


def room_cli_env() -> dict:
    """Node's fetch reaches Cloudroom over IPv4 first (P-0090: dual-stack tries all four addresses)."""
    opts = [o for o in os.environ.get("NODE_OPTIONS", "").split() if o]
    if "--dns-result-order=ipv4first" not in opts:
        opts.append("--dns-result-order=ipv4first")
    return {"NODE_OPTIONS": " ".join(opts)}


def blocker(r: dict, rows: list[dict]) -> str:
    """Why this copy must not be removed or moved, beyond its own state ('' = nothing stops it)."""
    path = r["path"]
    for p in {os.path.realpath(os.getcwd()), str(ROOT), os.path.realpath(str(home()))}:
        if (p + "/").startswith(path + "/"):
            return f"in use ({p})"
    for x in rows:
        if x is r or not x["path"].startswith(path + "/"):
            continue
        if (x.get("claim") or {}).get("by") or x.get("state") in ("claimed", "unpushed", "dirty"):
            return f"holds {x['path']} ({x.get('state')})"
    m = re.match(r"cloudroom:(thr_[a-z0-9]+)", r.get("made_by") or "")
    if not m and "/.cloudroom" in path:
        return "Cloudroom's own checkout (no thread names it)"
    if r.get("kind") == "scratch" and not r.get("project") and not path.startswith("/tmp/"):
        return "unregistered scratch outside /tmp (a tool's cache, perhaps); a person must say"
    if m:
        rc, out = run([os.environ.get("COPIES_ROOM_CLI", "room-cli"), "thread", "show", m.group(1), "--json"],
                      timeout=60, env=room_cli_env())
        try:
            t = json.loads(out)
            t = t.get("thread", t)
            if not t.get("archivedAt"):
                return f"its Cloudroom thread {m.group(1)} is open"
        except (ValueError, AttributeError):
            return f"its Cloudroom thread {m.group(1)} could not be asked"
    return ""


def cmd_clean(a) -> int:
    machine = this_machine()
    pol, reg = policy(), Registry()
    if a.apply:
        begin()
    doc = scan_local(machine, False)                     # judge on what is true now, not on a stale ledger
    drive = drive_for(pol, machine)
    out: list[str] = []
    freed = 0
    t = now()
    quiet = float(pol.get("rescue_quiet_hours", 24)) / 24
    # 1. rescue: unpushed or uncommitted work in a copy nobody claims and nobody touched lately
    for r in doc["copies"]:
        if r.get("kind") in ("archive", "submodule") or r.get("state") not in ("unpushed", "dirty"):
            continue
        if (r.get("claim") or {}).get("by"):
            continue
        if (r.get("idle_days") or 0) < quiet:
            out.append(f"keep    {r['path']} — work touched within {pol.get('rescue_quiet_hours', 24)}h; its maker may be at it")
            continue
        if (r.get("rescued") or {}).get("at", "") >= (r.get("last_touch") or "~"):
            held = (r.get("held_back") or {}).get("count") or 0
            out.append(f"keep    {r['path']} — its work was rescued to {r['rescued']['branch']}"
                       + (f", {held} file(s) held back on disk" if held else "")
                       + " and nothing moved since")
            continue
        if not r.get("project"):
            out.append(f"keep    {r['path']} — unregistered: the rescue pushes only to a registered project's remote")
            continue
        if r.get("confidential") or reg.confidential(reg.by_id.get(r.get("project") or "")):
            out.append(f"keep    {r['path']} — confidential (RULES/15): its work is never committed or pushed by the clean-up")
            continue
        if "/.cloudroom" in r["path"] and not str(r.get("made_by") or "").startswith("cloudroom:"):
            out.append(f"keep    {r['path']} — Cloudroom's own checkout")
            continue
        if (r.get("dirty") or 0) == 0 and (r.get("unpushed") or 0) == 0:
            out.append(f"keep    {r['path']} — only stashes; a person must look")
            continue
        rescue(r, machine, reg, a.apply, out)
    if a.apply:
        save_ledger(machine, doc)                         # keep the rescue marks, then judge again on what is true now
        doc = scan_local(machine, False)
    # 2. delete copies the ledger judges safe (landed or pushed-and-idle worktrees and scratch clones)
    for r in doc["copies"]:
        if r.get("state") != "safe-to-delete" or r.get("nested_in") and any(
                x["path"] == r["nested_in"] and x.get("kind") == "archive" for x in doc["copies"]):
            continue
        why = blocker(r, doc["copies"])
        if why:
            out.append(f"keep    {r['path']} — {why}")
            continue
        if a.apply:
            fresh = inspect(r["path"], machine, pol, reg, r, False)
            if not fresh or fresh.get("state") != "safe-to-delete":
                out.append(f"keep    {r['path']} — changed since the scan ({(fresh or {}).get('state')})")
                continue
            if remove_copy(r, out):
                freed += r.get("size_mb") or 0
                doc["history"].append({"at": iso(now()), "event": "deleted", "path": r["path"], "project": r.get("project"),
                                       "why": r.get("why"), "mb": r.get("size_mb")})
                out.append(f"deleted {r['path']} — {r.get('why')} ({(r.get('size_mb') or 0) / 1024:.1f} GB)")
        else:
            out.append(f"would delete {r['kind']} {r['path']} — {r.get('why')} ({(r.get('size_mb') or 0) / 1024:.1f} GB)")
            freed += r.get("size_mb") or 0
    # 3. build outputs in copies untouched for build_idle_days (ignored by git, so never tracked work)
    for r in doc["copies"]:
        if r.get("kind") == "archive" or (r.get("claim") or {}).get("by") or not r.get("builds") \
                or (r.get("idle_days") or 0) < pol["build_idle_days"] or not os.path.isdir(r["path"]):
            continue
        for b in r["builds"]:
            full = os.path.join(r["path"], b["path"])
            if not os.path.isdir(full) or git(r["path"], "check-ignore", "-q", b["path"], timeout=10)[0] != 0:
                continue
            if a.apply:
                shutil.rmtree(full, ignore_errors=True)
                doc["history"].append({"at": iso(now()), "event": "build-cleared", "path": full, "mb": b["mb"]})
                out.append(f"cleared {full} ({b['mb'] / 1024:.1f} GB)")
            else:
                out.append(f"would clear {full} ({b['mb'] / 1024:.1f} GB)")
            freed += b["mb"]
    # 4. archive primary clones untouched for idle_days, clean and pushed, to this machine's external drive
    if drive.get("path"):
        root = os.path.expanduser(drive["path"])
        mounted = os.path.isdir(root)
        floor = float(drive.get("min_free_gb", pol["min_free_gb"]))
        for r in doc["copies"]:
            if r.get("kind") != "primary" or r.get("state") != "idle" or r.get("nested_in"):
                continue
            if r.get("confidential") and not drive.get("confidential_ok"):
                out.append(f"keep    {r['path']} — confidential; the drive is not approved for it (archive.{machine}.confidential_ok)")
                continue
            wts = [x for x in doc["copies"] if x.get("kind") == "worktree" and x["path"] != r["path"]
                   and git(x["path"], "rev-parse", "--path-format=absolute", "--git-common-dir", timeout=10)[1].strip()
                   == os.path.join(r["path"], ".git")]
            if wts:
                out.append(f"keep    {r['path']} — {len(wts)} worktree(s) still hang on it")
                continue
            why = blocker(r, doc["copies"])
            if why:
                out.append(f"keep    {r['path']} — {why}")
                continue
            if not mounted:
                out.append(f"keep    {r['path']} — idle {int(r.get('idle_days') or 0)} days; the drive {root} is not mounted")
                continue
            free = (disk_of([root]) or [{"free_gb": 0}])[0]["free_gb"]
            need = (r.get("size_mb") or 0) / 1024
            if free - need < floor:
                out.append(f"refuse  {r['path']} — the drive would fall to {free - need:.0f} GB, under the disk law ({floor:g} GB)")
                continue
            if a.apply:
                fresh = inspect(r["path"], machine, pol, reg, r, False)
                if not fresh or fresh.get("state") != "idle":
                    out.append(f"keep    {r['path']} — changed since the scan")
                    continue
                dest = archive_copy(r, drive, machine, out)
                if dest:
                    freed += r.get("size_mb") or 0
                    doc["history"].append({"at": iso(now()), "event": "archived", "path": r["path"], "to": dest,
                                           "project": r.get("project"), "mb": r.get("size_mb")})
                    out.append(f"archived {r['path']} → {dest}")
            else:
                out.append(f"would archive {r['path']} → {root} (idle {int(r.get('idle_days') or 0)} days, {need:.1f} GB)")
                freed += r.get("size_mb") or 0
    elif any(r.get("state") == "idle" for r in doc["copies"]):
        n = sum(1 for r in doc["copies"] if r.get("state") == "idle")
        out.append(f"note    {n} idle primary clone(s); no archive drive is named for {machine} in hodd/identity/project-copies.yaml")
    print("\n".join(out) or "nothing to clean")
    print(f"{'freed' if a.apply else 'would free'} about {freed / 1024:.1f} GB on {machine}" + ("" if a.apply else " — dry run; add --apply"))
    if a.apply:
        doc = dict(scan_local(machine, False), history=doc["history"])
        f = save_ledger(machine, doc)
        print(ship(f"projects: clean {machine}", [f]))
    return 0


# ── the door ─────────────────────────────────────────────────────────────────
def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="projects.sh", description="the fleet's project ledger")
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("scan"); s.add_argument("--fleet", action="store_true"); s.add_argument("--seat", type=lambda x: x.split(","))
    s.add_argument("--sizes", action="store_true", help="measure every size again"); s.add_argument("--print", action="store_true")
    s.add_argument("--no-ship", action="store_true"); s.add_argument("--path", action="append", help="record only this path (repeatable)")
    s = sub.add_parser("claim"); s.add_argument("ref"); s.add_argument("--path", required=True); s.add_argument("--by", required=True)
    s.add_argument("--note"); s.add_argument("--kind", choices=["primary", "worktree", "scratch"])
    s = sub.add_parser("release"); s.add_argument("--path", required=True)
    s = sub.add_parser("held"); s.add_argument("path")
    s = sub.add_parser("where"); s.add_argument("ref"); s.add_argument("--json", action="store_true")
    s = sub.add_parser("copies"); s.add_argument("--company"); s.add_argument("--machine"); s.add_argument("--state"); s.add_argument("--json", action="store_true")
    s = sub.add_parser("disk"); s.add_argument("--company"); s.add_argument("--machine"); s.add_argument("--top", type=int, default=10)
    s = sub.add_parser("page"); s.add_argument("--ship", action="store_true")
    s = sub.add_parser("digest")
    s = sub.add_parser("import"); s.add_argument("files", nargs="+"); s.add_argument("--machine")
    s.add_argument("--archive-on", help="the machine whose drive holds the moved copies (default: --machine)")
    s = sub.add_parser("clean"); s.add_argument("--apply", action="store_true")
    a = ap.parse_args(argv)
    return {"scan": cmd_scan, "claim": cmd_claim, "release": cmd_release, "held": cmd_held, "where": cmd_where,
            "copies": cmd_copies, "disk": cmd_disk, "page": cmd_page, "digest": cmd_digest, "import": cmd_import,
            "clean": cmd_clean}[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())
