#!/usr/bin/env python3
"""project_clone.py — raise a project's clone on this seat only when it is needed, and drop it only when it
holds nothing that lives nowhere else (plan 346.2). Called by `projects.sh clone|evict`.

  clone <id> [--shallow] [--sparse <dir>]...   # print this seat's clone; make it first if there is none
  evict <id> [--apply]                         # remove it. Dry run unless --apply; refuses local-only work

The remote comes from the registry row (git: url, or host/owner/repo). A new clone lands in
$YMIR_PROJECTS_DIR/<id> (default ~/CodeP) and is written to the row as clones.<seat>, keeping every other line.
Exit: 0 ok · 1 refused (the reason is named) · 2 usage
"""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import projects_status as ps  # noqa: E402 — the one reader of the registry and of "this seat's clone"
from registry_guard import RegistryError, write_validated  # noqa: E402

# Directories a build or an install makes again; an ignored file anywhere else may be the only copy of something.
REBUILDABLE = {"node_modules", "dist", "build", "target", "out", ".venv", "venv", "__pycache__", ".next",
               ".cache", ".pytest_cache", ".ruff_cache", ".mypy_cache", "coverage", ".gradle"}


def die(msg: str, help_: str = "", code: int = 1) -> None:
    sys.stderr.write(f"error: {msg}\n" + (f"help: {help_}\n" if help_ else ""))
    raise SystemExit(code)


def git(*args: str, cwd: str | None = None) -> tuple[int, str]:
    r = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True)
    return r.returncode, r.stdout if r.returncode == 0 else r.stderr


def seat() -> str:
    return ps.this_seat()


def row_of(pid: str) -> dict:
    for p in ps.registry():
        if str(p.get("id")) == pid:
            return p
    die(f"{pid} is not in the registry", "projects.sh add <repo-url>")
    return {}


def remote_of(p: dict) -> str:
    g = p.get("git") or {}
    if g.get("url"):
        return str(g["url"])
    if g.get("owner") and g.get("repo"):
        host = g.get("host") or "github.com"
        return f"https://{host}/{g['owner']}/{g['repo']}.git"
    return ""


def registry_path() -> Path:
    return ps.home() / "hodd" / "identity" / "projects.yaml"


def set_clone(pid: str, who: str, path: str | None) -> None:
    """Add or drop `clones.<who>` in one row, by line, so comments and every other key survive."""
    begin()
    reg = registry_path()
    lines = reg.read_text(encoding="utf-8").splitlines(keepends=True)
    head = re.compile(rf"( *)- id:\s*['\"]?{re.escape(pid)}['\"]?\s*$")
    start = next((i for i, l in enumerate(lines) if head.match(l)), None)
    if start is None:
        die(f"no `- id: {pid}` line in {reg}", "edit the row by hand")
    dash = len(head.match(lines[start]).group(1))
    key = " " * (dash + 2)
    end = next((i for i in range(start + 1, len(lines))
                if lines[i].strip() and not lines[i].lstrip().startswith("#")
                and len(lines[i]) - len(lines[i].lstrip(" ")) <= dash), len(lines))
    block = next((i for i in range(start, end) if re.match(rf"{key}clones:\s*$", lines[i])), None)
    if block is None:
        if path is None:
            return
        lines[start + 1:start + 1] = [f"{key}clones:\n", f"{key}  {who}: {path}\n"]
    else:
        last = block + 1
        while last < end and lines[last].startswith(key + "  "):
            last += 1
        have = next((i for i in range(block + 1, last) if lines[i].split(":", 1)[0].strip() == who), None)
        if path is None:
            if have is None:
                return
            del lines[have]
            if last - block == 2:
                del lines[block]
        elif have is None:
            lines.insert(last, f"{key}  {who}: {path}\n")
        else:
            lines[have] = f"{key}  {who}: {path}\n"
    try:
        write_validated(reg, "".join(lines))
    except RegistryError as why:
        die(f"refused to write {reg}: {why}", "fix the registry so it loads; nothing was written")
    ship(f"projects: {pid} {'cloned on' if path else 'evicted from'} {who}")


def begin() -> None:
    """BEGIN WITH A PULL (RULES/50) before reading and rewriting the home's registry."""
    home, door = ps.home(), ps.ROOT / "bin" / "vault" / "home-sync.sh"
    if not (home / ".git").is_dir() or not door.is_file():
        return
    r = subprocess.run(["bash", str(door), "begin"], capture_output=True, text=True, timeout=180)
    if r.returncode != 0:
        die(f"could not refresh the home before editing {registry_path()}: {(r.stderr or r.stdout).strip()}",
            "resolve the home conflict, then retry")


def ship(message: str) -> None:
    home, door = ps.home(), ps.ROOT / "bin" / "vault" / "home-sync.sh"
    if not (home / ".git").is_dir() or not door.is_file():
        return
    r = subprocess.run(["bash", str(door), "ship", message, "hodd/identity/projects.yaml"],
                       capture_output=True, text=True)
    if r.returncode != 0:
        sys.stderr.write(f'home: not shipped — run bin/vault/home-sync.sh ship "{message}" hodd/identity/projects.yaml\n')


def clone(pid: str, shallow: bool, sparse: list[str]) -> None:
    p = row_of(pid)
    have = ps.clone_here(p, seat())
    if have:
        print(have)
        return
    url = remote_of(p)
    if not url:
        die(f"{pid} names no remote", f"add `git: {{owner, repo}}` (or git.url) to its row in {registry_path()}")
    dest = Path(os.environ.get("YMIR_PROJECTS_DIR") or Path.home() / "CodeP") / pid
    if dest.exists():
        die(f"{dest} already exists and the registry does not know it", f"projects.sh add {dest}")
    dest.parent.mkdir(parents=True, exist_ok=True)
    need = int(os.environ.get("PROJECTS_MIN_FREE_GB") or 40)
    free = shutil.disk_usage(dest.parent).free // (1024 ** 3)
    if free < need:
        die(f"only {free} GB free; the disk law keeps {need} GB", "evict an idle clone: projects.sh evict <id>")
    args = ["clone", "-q"]
    if shallow:
        args += ["--depth", "1"]
    if sparse:
        args += ["--filter=blob:none", "--sparse"]
    code, out = git(*args, url, str(dest))
    if code != 0:
        die(f"clone failed: {out.strip()}")
    if sparse:
        code, out = git("sparse-checkout", "set", *sparse, cwd=str(dest))
        if code != 0:
            die(f"sparse checkout failed: {out.strip()}", f"the full clone stands at {dest}")
    set_clone(pid, seat(), str(dest))
    print(dest)


def held(path: str) -> str:
    """Why this clone may not be removed; '' when everything in it can be had again."""
    code, out = git("status", "--porcelain", "--ignored", "--untracked-files=normal", cwd=path)
    if code != 0:
        return f"git cannot read it: {out.strip()}"
    changed = [l[3:] for l in out.splitlines() if not l.startswith("!!")]
    if changed:
        return f"uncommitted work: {', '.join(changed[:5])}"
    kept = [l[3:] for l in out.splitlines()
            if l.startswith("!!") and not REBUILDABLE & set(Path(l[3:]).parts)]
    if kept:
        return f"ignored files that may be the only copy: {', '.join(kept[:5])}"
    if git("stash", "list", cwd=path)[1].strip():
        return "a stash holds work"
    if sum(l.startswith("worktree ") for l in git("worktree", "list", "--porcelain", cwd=path)[1].splitlines()) > 1:
        return "a linked worktree stands on it (projects.sh reap <id>)"
    remotes = git("remote", cwd=path)[1].split()
    if not remotes:
        return "it has no remote, so all of it is unpushed"
    # Every local ref counts — branches, tags, notes and custom refs — except remote-tracking refs and the stash.
    code, out = git("for-each-ref", "--format=%(refname)", cwd=path)
    if code != 0:
        return f"git cannot list its refs: {out.strip()}"
    local = [r for r in out.splitlines()
             if r and not r.startswith("refs/remotes/") and r != "refs/stash"]
    unpushed: list[str] = []
    for ref in ["HEAD", *local]:
        code, typ = git("cat-file", "-t", ref, cwd=path)
        if code != 0 or typ.strip() not in ("commit", "tag"):
            continue  # an unborn HEAD, or a ref to a non-commit object (checked against the remote below)
        code, out = git("log", "--oneline", "-1", ref, "--not", "--remotes", cwd=path)
        if code != 0:
            return f"unpushed commits: git cannot read {ref}: {out.strip()}"
        if out.strip():
            unpushed.append(f"{ref}: {out.strip()}")
    if unpushed:
        return f"unpushed commits: {'; '.join(unpushed[:3])}"
    # Tags, notes and custom refs can be absent from the remote even when their commits are already there.
    code, out = git("ls-remote", "--refs", remotes[0], cwd=path)
    if code != 0:
        return f"cannot reach {remotes[0]} to prove the clone is pushed: {out.strip()}"
    remote_refs = {parts[1]: parts[0] for parts in (line.split() for line in out.splitlines())
                   if len(parts) == 2}
    missing = []
    for ref in local:
        if ref.startswith("refs/heads/"):
            continue
        code, oid = git("rev-parse", ref, cwd=path)
        if code != 0 or remote_refs.get(ref) != oid.strip():
            missing.append(ref)
    if missing:
        return f"local refs missing from the remote: {', '.join(missing[:5])}"
    return ""


def evict(pid: str, apply: bool) -> None:
    p = row_of(pid)
    path = ps.clone_here(p, seat())
    if not path:
        die(f"no clone of {pid} on this seat", "nothing to evict")
    real = os.path.realpath(path)
    for mine in (os.getcwd(), str(ps.ROOT)):
        if (os.path.realpath(mine) + os.sep).startswith(real + os.sep):
            die(f"you stand in {real} (or this door runs from it)", "run it from outside the clone")
    if not os.path.isdir(os.path.join(real, ".git")):
        die(f"{real} is not a primary clone", "a worktree is removed by projects.sh reap")
    why = held(real)
    if why:
        die(f"{pid} stays: {why}", f"push or move it, then run: projects.sh evict {pid} --apply")
    if not apply:
        print(f"would evict {real} — clean and pushed; add --apply")
        return
    shutil.rmtree(real)
    set_clone(pid, seat(), None)
    print(f"evicted {real}")


def main(argv: list[str]) -> None:
    if argv[:1] in (["-h"], ["--help"]):
        print(__doc__)
        return
    if len(argv) < 2 or argv[0] not in ("clone", "evict"):
        die("usage: projects.sh clone <id> [--shallow] [--sparse <dir>]... | evict <id> [--apply]", "", 2)
    verb, pid, rest = argv[0], argv[1], argv[2:]
    shallow = apply = False
    sparse: list[str] = []
    while rest:
        a = rest.pop(0)
        if verb == "clone" and a == "--shallow":
            shallow = True
        elif verb == "clone" and a == "--sparse" and rest:
            sparse.append(rest.pop(0))
        elif verb == "evict" and a == "--apply":
            apply = True
        else:
            die(f"unknown flag {a}", "projects.sh --help", 2)
    if verb == "clone":
        clone(pid, shallow, sparse)
    else:
        evict(pid, apply)


if __name__ == "__main__":
    main(sys.argv[1:])
