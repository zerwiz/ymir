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
RETIRED = ("hodd/state/", "hodd/life/", "hodd/workspaces/", "hodd/saves/assistant/")  # retired-path-ok: the hold that refuses them
# Runtime artefacts that belong on the home's state shelf, never inside the record (plan 442).
RUNTIME_NAME = re.compile(r"(^|/)([^/]*\.(lock|pid|sock|lease|woke)|[^/]*\.status)$")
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

    # ── the same questions for many paths: one git process each, never one a file ──
    def blobs(self, commit: str) -> dict[str, str]:
        """path -> blob for every file of a commit."""
        listed = self.run("ls-tree", "-r", "-z", "--full-tree", commit).stdout.decode()
        rows = (row.split("\t", 1) for row in listed.split("\0") if row)
        return {rel: meta.split()[2] for meta, rel in rows}

    def file_hashes(self, rels: list[str]) -> dict[str, str]:
        """file_hash for each path."""
        out = {rel: ABSENT for rel in rels}
        here = [rel for rel in out if (self.path / rel).is_file()]
        # git reads one path a line and unquotes a leading quote: those two are asked alone
        odd = {rel for rel in here if "\n" in rel or rel.startswith('"')}
        plain = [rel for rel in here if rel not in odd]
        if plain:
            done = self.run("hash-object", "-w", "--stdin-paths", input="".join(f"{r}\n" for r in plain).encode())
            out.update(zip(plain, done.stdout.decode().split()))
        out.update({rel: self.file_hash(rel) for rel in odd})
        return out

    def contents(self, blobs: set[str]) -> dict[str, bytes]:
        """content for each blob."""
        out = {ABSENT: b""}
        wanted = sorted(set(blobs) - {ABSENT})
        if not wanted:
            return out
        data = self.run("cat-file", "--batch", input="".join(f"{b}\n" for b in wanted).encode()).stdout
        at = 0
        for blob in wanted:
            end = data.index(b"\n", at)
            head = data[at:end].split()
            if len(head) != 3:
                raise DoorError(f"git cat-file: {blob} is missing from this clone", 503)
            size = int(head[2])
            out[blob] = data[end + 1:end + 1 + size]
            at = end + size + 2
        return out

    def attrs(self, rels: list[str]) -> dict[str, dict[str, str]]:
        """The merge and filter attributes of each path, as attr() spells them."""
        out: dict[str, dict[str, str]] = {rel: {"merge": "", "filter": ""} for rel in rels}
        if not out:
            return out
        fields = self.run("check-attr", "-z", "--stdin", "merge", "filter",
                          input="".join(f"{r}\0" for r in out).encode()).stdout.decode().split("\0")
        for rel, name, value in zip(fields[0::3], fields[1::3], fields[2::3]):
            out[rel][name] = "" if value in ("unspecified", "unset") else value
        return out

    def no_filter(self, name: str) -> str:
        """Why this clone cannot run the named clean filter, or ''."""
        if name and not self.run("config", "--get", f"filter.{name}.clean", check=False).stdout.strip():
            return f"filter.{name}.clean is not configured"
        return ""

    def cleaned_all(self, rels: list[str], attrs: dict, hashes: dict[str, str]) -> dict[str, bytes]:
        """cleaned for each path, from attrs() and file_hashes() of the same paths."""
        why = {name: self.no_filter(name) for name in {attrs[rel]["filter"] for rel in rels}}
        for rel in rels:
            if why[attrs[rel]["filter"]]:
                raise self.cannot_redact(rel, why[attrs[rel]["filter"]])
        data = self.contents({hashes[rel] for rel in rels})
        return {rel: data[hashes[rel]] for rel in rels}

    @staticmethod
    def cannot_redact(rel: str, why: str) -> DoorError:
        return DoorError(f"{rel}: this clone cannot redact it ({why}) — run bin/vault/home-sync.sh setup", 503)

    def cleaned(self, rel: str) -> bytes:
        """The working file as git would commit it: a redacted path never leaves a seat raw."""
        missing = self.unfiltered(rel)
        if missing:
            raise self.cannot_redact(rel, missing)
        return self.content(self.file_hash(rel))

    def attr(self, name: str, rel: str) -> str:
        value = self.out("check-attr", name, "--", rel).rsplit(": ", 1)[-1]
        return "" if value in ("unspecified", "unset") else value

    def unfiltered(self, rel: str) -> str:
        return self.no_filter(self.attr("filter", rel))

    def tracked(self, rel: str) -> bool:
        return self.ok("ls-files", "--error-unmatch", "--", rel)

    def ignored(self, rel: str) -> bool:
        return not self.tracked(rel) and self.ok("check-ignore", "-q", "--", rel)

    def has_commit(self, commit: str) -> bool:
        return bool(commit) and self.ok("cat-file", "-e", f"{commit}^{{commit}}")

    def is_ancestor(self, old: str, new: str) -> bool:
        return self.ok("merge-base", "--is-ancestor", old, new)


def _logical(rel: str) -> str:
    """The shelf name the law knows: a tracked shelf that a symlink aliases (the heart's
    hodd -> private-hodd) is judged under its logical hodd/ name."""
    return "hodd/" + rel[len("private-hodd/"):] if rel.startswith("private-hodd/") else rel


def safe_path(home: Path, rel: str) -> str:
    """A path inside the home, spelled the way git tracks it. Anything that could leave it is refused."""
    if not isinstance(rel, str) or not rel or "\0" in rel or "\n" in rel or rel.startswith(("/", "-", ":")):
        raise DoorError(f"not a path inside the home: {rel!r}")
    parts = rel.split("/")
    if any(p in ("", ".", "..") or p.lower() == ".git" for p in parts):
        raise DoorError(f"not a path inside the home: {rel!r}")
    real_home = home.resolve()
    target = (home / rel).resolve()
    if not target.is_relative_to(real_home):
        raise DoorError(f"{rel} leads out of the home through a link", 403)
    # A symlink inside the home (the 2026-12-17 reorg: hodd -> private-hodd) is followed, so a path
    # names the file as git tracks it and `git add` does not refuse a path beyond a symbolic link.
    real = target.relative_to(real_home)
    return rel if real == Path(rel) else real.as_posix()


def plaintext_secret_path(rel: str) -> bool:
    logical = _logical(rel)
    return logical.startswith("hodd/secrets/") and not rel.endswith(".age")


def is_append_only(repo: Repo, rel: str, merge: str | None = None) -> bool:
    """merge: the path's merge attribute, when the caller already asked for many at once."""
    return (any(fnmatch.fnmatchcase(_logical(rel), p) for p in APPEND_PATTERNS)
            or (repo.attr("merge", rel) if merge is None else merge) == "union")


def is_log(rel: str) -> bool:
    """A file where even a reordered union is still right, so added lines can always be appended."""
    return rel.endswith(".jsonl") or _logical(rel) == "hodd/memory/runes_audit.md"


def is_retired_runtime(rel: str) -> bool:
    """A path that is runtime state, not record: never shipped and never a held file (plan 442)."""
    return _logical(rel).startswith(RETIRED) or bool(RUNTIME_NAME.search(rel))


def hold_reason(rel: str, data: bytes) -> str:
    """Why the one-time migration leaves a file where it is, or ''."""
    logical = _logical(rel)
    if BACKUP_NAME.search(rel.rsplit("/", 1)[-1]):
        return "a backup copy"
    if rel.startswith("config/") or rel.rsplit("/", 1)[-1].startswith(".env"):
        return "per-seat config"
    if logical.startswith(RETIRED):
        return "a retired path"
    if RUNTIME_NAME.search(rel):
        return "a runtime artefact — it belongs in state/"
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
