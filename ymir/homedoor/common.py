"""What both sides of the home door agree on: git on the home, and what each path is."""
from __future__ import annotations

import contextlib
import fcntl
import fnmatch
import os
import re
import subprocess
import tempfile
from pathlib import Path

ABSENT = "absent"
# The heart's one writer lock. bin/vault/home-sync.sh takes the same file on the heart.
LOCK_NAME = "ymir-home-door.lock"
# Logs that only ever grow. A file git already merges by union is one too.
APPEND_PATTERNS = (
    "hodd/memory/runes_audit.md",
    "hodd/memory/daily/*.md",
    "hodd/memory/*.jsonl",
    "hodd/rooms/*.jsonl",
    "hodd/saves/*.jsonl",
    "svartalfaheim/*.jsonl",
)
RETIRED = ("hodd/state/", "hodd/life/", "hodd/workspaces/")  # retired-path-ok: the hold that refuses them
BACKUP_NAME = re.compile(r"(\.(bak|orig|rej|swp|tmp)([.\-_].*)?$)|(~$)|(\.bak\b)|(\.pre-[^/]*$)")
SECRET_NAME = re.compile(r"(^|/)(id_(rsa|ed25519|ecdsa)|[^/]*\.(pem|key|p12|pfx))$")
SECRET_TEXT = re.compile(
    rb"-----BEGIN [A-Z ]*PRIVATE KEY-----"
    rb"|\bAGE-SECRET-KEY-1[0-9A-Z]{20,}"
    rb"|\b(sk-[A-Za-z0-9_-]{24,}|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}"
    rb"|AKIA[0-9A-Z]{16}|xox[abprs]-[A-Za-z0-9-]{20,})"
    rb"|\b\d{8,10}:AA[A-Za-z0-9_-]{30,}"
    rb"|(?i:(password|passwd|api[_-]?key|secret|token))\s*[=:]\s*[\"']?[A-Za-z0-9+/_\-]{20,}"
)


class DoorError(Exception):
    """A refusal or a failure, with the HTTP status the door answers it with."""

    def __init__(self, message: str, status: int = 400, **extra):
        super().__init__(message)
        self.status, self.extra = status, extra


class Repo:
    """git on one clone of the home. Variables a hook exports are never inherited."""

    def __init__(self, path: Path):
        self.path = Path(path)

    def run(self, *args: str, input: bytes | None = None, check: bool = True) -> subprocess.CompletedProcess:
        env = {k: v for k, v in os.environ.items()
               if k not in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_PREFIX")}
        env["LC_ALL"] = "C"
        done = subprocess.run(["git", "-c", "core.quotepath=false", "-C", str(self.path), *args],
                              input=input, capture_output=True, env=env, timeout=600)
        if check and done.returncode != 0:
            raise DoorError(f"git {args[0]} failed: {done.stderr.decode(errors='replace').strip()[:400]}", 503)
        return done

    def out(self, *args: str) -> str:
        return self.run(*args).stdout.decode(errors="replace").strip()

    def ok(self, *args: str) -> bool:
        return self.run(*args, check=False).returncode == 0

    def git_dir(self) -> Path:
        return Path(self.out("rev-parse", "--absolute-git-dir"))

    def head(self) -> str:
        return self.out("rev-parse", "HEAD")

    def blob(self, commit: str, rel: str) -> str:
        done = self.run("rev-parse", "-q", "--verify", f"{commit}:{rel}", check=False)
        return done.stdout.decode().strip() if done.returncode == 0 else ABSENT

    def content(self, blob: str) -> bytes:
        return b"" if blob == ABSENT else self.run("cat-file", "blob", blob).stdout

    def hash_bytes(self, rel: str, data: bytes) -> str:
        """The blob git would commit for these bytes at this path (its clean filter applied)."""
        return self.run("hash-object", "-w", f"--path={rel}", "--stdin", input=data).stdout.decode().strip()

    def file_hash(self, rel: str) -> str:
        file = self.path / rel
        return self.hash_bytes(rel, file.read_bytes()) if file.is_file() else ABSENT

    # Batched forms of blob / file_hash / attr: one git process for any number of files. A seat holding
    # thousands of files made ~30,000 git calls per refresh, so every claim took minutes.
    def blobs(self, commit: str, rels) -> dict[str, str]:
        listed = self.run("ls-tree", "-r", "-z", "--full-tree", commit).stdout.decode()
        found = {}
        for row in listed.split("\0"):
            meta, tab, rel = row.partition("\t")
            if tab:
                found[rel] = meta.split()[2]
        return {rel: found.get(rel, ABSENT) for rel in rels}

    def file_hashes(self, rels) -> dict[str, str]:
        out = dict.fromkeys(rels, ABSENT)
        files = [r for r in out if (self.path / r).is_file()]
        # a name git would read as quoted, or split in two, goes one by one
        odd = [r for r in files if "\n" in r or r.startswith('"')]
        plain = [r for r in files if r not in set(odd)]
        out.update({r: self.file_hash(r) for r in odd})
        if plain:
            done = self.run("hash-object", "-w", "--stdin-paths", input="".join(r + "\n" for r in plain).encode())
            out.update(zip(plain, done.stdout.decode().split()))
        return out

    def attrs(self, name: str, rels) -> dict[str, str]:
        rels = list(rels)
        if not rels:
            return {}
        done = self.run("check-attr", "-z", "--stdin", name, input="".join(r + "\0" for r in rels).encode())
        cells = done.stdout.decode().split("\0")
        return {cells[i]: "" if cells[i + 2] in ("unspecified", "unset") else cells[i + 2]
                for i in range(0, len(cells) - 2, 3)}

    def cleaned(self, rel: str) -> bytes:
        """The working file as git would commit it: a redacted path never leaves a seat raw."""
        missing = self.unfiltered(rel)
        if missing:
            raise DoorError(f"{rel}: this clone cannot redact it ({missing}) — run bin/vault/home-sync.sh setup", 503)
        return self.content(self.file_hash(rel))

    def attr(self, name: str, rel: str) -> str:
        value = self.out("check-attr", name, "--", rel).rsplit(": ", 1)[-1]
        return "" if value in ("unspecified", "unset") else value

    def unfiltered(self, rel: str) -> str:
        name = self.attr("filter", rel)
        if not name:
            return ""
        if not self.run("config", "--get", f"filter.{name}.clean", check=False).stdout.strip():
            return f"filter.{name}.clean is not configured"
        return ""

    def tracked(self, rel: str) -> bool:
        return self.ok("ls-files", "--error-unmatch", "--", rel)

    def ignored(self, rel: str) -> bool:
        return not self.tracked(rel) and self.ok("check-ignore", "-q", "--", rel)

    def has_commit(self, commit: str) -> bool:
        return bool(commit) and self.ok("cat-file", "-e", f"{commit}^{{commit}}")

    def is_ancestor(self, old: str, new: str) -> bool:
        return self.ok("merge-base", "--is-ancestor", old, new)


def safe_path(home: Path, rel: str) -> str:
    """A path inside the home, spelled one way. Anything that could leave it is refused."""
    if not isinstance(rel, str) or not rel or "\0" in rel or "\n" in rel or rel.startswith(("/", "-", ":")):
        raise DoorError(f"not a path inside the home: {rel!r}")
    parts = rel.split("/")
    if any(p in ("", ".", "..") or p.lower() == ".git" for p in parts):
        raise DoorError(f"not a path inside the home: {rel!r}")
    if not (home / rel).resolve().is_relative_to(home.resolve()):
        raise DoorError(f"{rel} leads out of the home through a link", 403)
    return rel


def plaintext_secret_path(rel: str) -> bool:
    return rel.startswith("hodd/secrets/") and not rel.endswith(".age")


def is_append_only(repo: Repo, rel: str) -> bool:
    return any(fnmatch.fnmatchcase(rel, p) for p in APPEND_PATTERNS) or repo.attr("merge", rel) == "union"


def append_only(repo: Repo, rels) -> set[str]:
    """is_append_only for many files at once."""
    named = {r for r in rels if any(fnmatch.fnmatchcase(r, p) for p in APPEND_PATTERNS)}
    return named | {r for r, v in repo.attrs("merge", [r for r in rels if r not in named]).items() if v == "union"}


def is_log(rel: str) -> bool:
    """A file where even a reordered union is still right, so added lines can always be appended."""
    return rel.endswith(".jsonl") or rel == "hodd/memory/runes_audit.md"


def hold_reason(rel: str, data: bytes) -> str:
    """Why the one-time migration leaves a file where it is, or ''."""
    if BACKUP_NAME.search(rel.rsplit("/", 1)[-1]):
        return "a backup copy"
    if rel.startswith("config/") or rel.rsplit("/", 1)[-1].startswith(".env"):
        return "per-seat config"
    if rel.startswith(RETIRED):
        return "a retired path"
    if plaintext_secret_path(rel) or SECRET_NAME.search(rel):
        return "a secret's path"
    if not rel.endswith(".age") and SECRET_TEXT.search(data):
        return "secret-like content"
    return ""


def write_atomic(file: Path, data: bytes) -> None:
    file.parent.mkdir(parents=True, exist_ok=True)
    mode = file.stat().st_mode & 0o777 if file.exists() else 0o644
    fd, tmp = tempfile.mkstemp(prefix=".door-", dir=file.parent)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
        os.chmod(tmp, mode)
        os.replace(tmp, file)
    finally:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(tmp)


@contextlib.contextmanager
def locked(file: Path):
    file.parent.mkdir(parents=True, exist_ok=True)
    with open(file, "a") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(handle, fcntl.LOCK_UN)
