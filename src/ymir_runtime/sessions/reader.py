"""The vendored `session-scan` reader: verify the pinned tarball, unpack it once, stream its events."""

from __future__ import annotations

import base64
import hashlib
import json
import shutil
import subprocess
import tarfile
import tempfile
from pathlib import Path, PurePosixPath
from typing import Iterator, Mapping

from .common import CODE_ROOT, ScanError, state_dir

VERSION = "0.1.0"
INTEGRITY = "SU+xyNrBBYrdWf12qMfYd8i7Sax8Zhnw+sQq4D5eaO4WWWp6eERN9zAl9676t4+wbw90anOZWQA4Ho52tNd8Og=="
TARBALL = CODE_ROOT / "tools" / "session-scan" / f"session-scan-{VERSION}.tgz"
DRIVER = CODE_ROOT / "tools" / "session-scan" / "read.mjs"


def extract(archive: tarfile.TarFile, dest: Path) -> None:
    """Unpack into dest. A Python without tarfile's filters (3.9.6) refuses `filter=`, so the members are checked here."""
    if hasattr(tarfile, "data_filter"):
        archive.extractall(dest, filter="data")
        return
    members = archive.getmembers()
    for member in members:
        path = PurePosixPath(member.name)
        if not (member.isfile() or member.isdir()) or path.is_absolute() or ".." in path.parts:
            raise ScanError(f"unsafe member in the session-scan tarball: {member.name}")
    archive.extractall(dest, members=members)


def unpacked(env: Mapping[str, str]) -> Path:
    target = state_dir(env) / f"session-scan-{VERSION}"
    if (target / "package" / "dist").is_dir():
        return target / "package"
    digest = base64.b64encode(hashlib.sha512(TARBALL.read_bytes()).digest()).decode()
    if digest != INTEGRITY:
        raise ScanError(f"{TARBALL.name} does not match its pinned integrity; restore it from git")
    target.parent.mkdir(parents=True, exist_ok=True)
    fresh = Path(tempfile.mkdtemp(dir=target.parent))
    with tarfile.open(TARBALL) as archive:
        extract(archive, fresh)
    shutil.rmtree(target, ignore_errors=True)
    fresh.rename(target)
    return target / "package"


def read(files: list[Path], env: Mapping[str, str]) -> Iterator[tuple[Path, list[dict], str]]:
    """(file, its events, error) for each file, in order. An error keeps the events read before it."""
    if not files:
        return
    node = shutil.which("node", path=env.get("PATH"))
    if not node:
        raise ScanError("node is not on PATH; the session reader needs Node 22.18 or newer")
    package = unpacked(env)
    with tempfile.TemporaryFile("w+", encoding="utf-8") as listing, tempfile.TemporaryFile("w+") as errors:
        json.dump([str(f) for f in files], listing)
        listing.seek(0)
        process = subprocess.Popen([node, str(DRIVER), str(package)], stdin=listing, stdout=subprocess.PIPE,
                                   stderr=errors, text=True, encoding="utf-8", env=dict(env))
        events: list[dict] = []
        finished = 0
        with process.stdout:
            for line in process.stdout:
                row = json.loads(line)
                if "event" in row:
                    events.append(row["event"])
                    continue
                yield files[row["i"]], events, row.get("error", "")
                events, finished = [], finished + 1
        if process.wait() != 0 or finished != len(files):
            errors.seek(0)
            raise ScanError(f"the session reader stopped after {finished} of {len(files)} files: "
                            f"{errors.read()[-300:].strip()}")
