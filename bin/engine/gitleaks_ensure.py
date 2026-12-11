#!/usr/bin/env python3
# card:
#   id: gitleaks-ensure
#   does: install the pinned, checksum-verified gitleaks user-locally, for the secret scan
#   when: the secret scan says gitleaks is not on PATH; a new seat
#   run: python3 bin/engine/gitleaks_ensure.py ensure
#   effect: write, network
# end card
"""gitleaks_ensure.py — the secret scan's one binary, pinned, user-local, no sudo.

  gitleaks_ensure.py ensure     install the pinned version when this seat does not hold it
  gitleaks_ensure.py status     say what this seat has; change nothing

The official release archive is checked against a pinned SHA-256 before it is unpacked, into
~/.local/bin ($YMIR_GITLEAKS_DIR), where bin/gates/secret-scan.sh looks first. Linux (Omarchy,
other distributions, WSL2) and macOS, x86_64 and arm64.
Exit: 0 the pinned gitleaks is there · 1 it is not · 2 usage.
"""
import hashlib
import os
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.request
from pathlib import Path

# The same version CI pins (.github/workflows/ymir-secret-scan.yml). The digests are the
# release's own gitleaks_<version>_checksums.txt.
VERSION = "8.30.1"
BASE = "https://github.com/gitleaks/gitleaks/releases/download"
DIGESTS = {
    "linux_x64": "551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb",
    "linux_arm64": "e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080",
    "darwin_x64": "dfe101a4db2255fc85120ac7f3d25e4342c3c20cf749f2c20a18081af1952709",
    "darwin_arm64": "b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5",
}
MACHINES = {"x86_64": "x64", "amd64": "x64", "aarch64": "arm64", "arm64": "arm64"}


def target() -> Path:
    return Path(os.environ.get("YMIR_GITLEAKS_DIR") or Path.home() / ".local/bin") / "gitleaks"


def version_of(binary: Path) -> str:
    try:
        got = subprocess.run([str(binary), "version"], capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return got.stdout.strip().removeprefix("v") if got.returncode == 0 else ""


def asset() -> str:
    """The release's name for this host, or '' when the release ships none we pin."""
    key = f"{platform.system().lower()}_{MACHINES.get(platform.machine().lower(), '')}"
    return key if key in DIGESTS else ""


def install() -> None:
    key = asset()
    if not key:
        raise SystemExit(f"gitleaks-ensure: no pinned build for {platform.system()} {platform.machine()}")
    url = f"{BASE}/v{VERSION}/gitleaks_{VERSION}_{key}.tar.gz"
    dest = target()
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as scratch:
        archive = Path(scratch) / "gitleaks.tar.gz"
        with urllib.request.urlopen(url, timeout=300) as response, open(archive, "wb") as out:
            shutil.copyfileobj(response, out)
        got = hashlib.sha256(archive.read_bytes()).hexdigest()
        if got != DIGESTS[key]:
            raise SystemExit(f"gitleaks-ensure: checksum mismatch for {url}: {got} — nothing was installed")
        # one member is read out by name: nothing else in the archive reaches the disk
        with tarfile.open(archive) as tar:
            member = tar.extractfile("gitleaks")
            if member is None:
                raise SystemExit(f"gitleaks-ensure: {url} holds no gitleaks binary — nothing was installed")
            fresh = dest.with_name(".gitleaks.new")
            fresh.write_bytes(member.read())
    fresh.chmod(0o755)
    os.replace(fresh, dest)


def say(state: str, detail: str) -> None:
    print(f'prereq[1]{{name,state,detail}}:\n  "gitleaks","{state}","{detail}"')


def main(argv: list[str]) -> int:
    if argv not in (["ensure"], ["status"]):
        print(__doc__)
        return 0 if argv in (["-h"], ["--help"]) else 2
    dest = target()
    if version_of(dest) == VERSION:
        say("present", f"{VERSION} at {dest}")
        return 0
    if argv == ["status"]:
        say("missing", "run: python3 bin/engine/gitleaks_ensure.py ensure")
        return 1
    try:
        install()
    except OSError as error:
        say("failed", f"could not install {VERSION}: {error}")
        return 1
    found = version_of(dest)
    say("installed" if found == VERSION else "failed", f"{found or 'it does not start'} at {dest}")
    return 0 if found == VERSION else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
