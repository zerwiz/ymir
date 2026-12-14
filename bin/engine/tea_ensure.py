#!/usr/bin/env python3
# card:
#   id: tea-ensure
#   does: install the pinned, checksum-verified tea (the Forgejo command line) user-locally
#   when: a seat works on a Forgejo repository; a new seat
#   run: python3 bin/engine/tea_ensure.py ensure
#   effect: write, network
# end card
"""tea_ensure.py — the Forgejo command line, pinned, user-local, no sudo, NO credentials.

  tea_ensure.py ensure     install the pinned version when this seat does not hold it
  tea_ensure.py status     say what this seat has; change nothing

The official release binary is checked against a pinned SHA-256 before it is put into ~/.local/bin
($YMIR_TEA_DIR). Nothing is logged in: a token is named by path in the home (bin/forge/forge_road.py).
Linux and macOS, x86_64 and arm64.  Exit: 0 the pinned tea is there · 1 it is not · 2 usage.
"""
import hashlib
import os
import platform
import subprocess
import sys
import urllib.request
from pathlib import Path

VERSION = "0.16.0"
BASE = "https://gitea.com/gitea/tea/releases/download"
# the release's own checksums.txt
DIGESTS = {
    "linux-amd64": "9c142c8a0b31485eea2387031c1c404f12b7141075eb4ffbd7ced49441590636",
    "linux-arm64": "0e14a036322eeb1fc55e266acafeb8490e523ed99f9232034ae74861e2339879",
    "darwin-amd64": "792fd7866a79ebb74d6cdbc01af0d8263e1814a0354911cf1e210fbec16f5bfb",
    "darwin-arm64": "f7f70f57dac1616d17edc0d010469648222642bf3462e09c05bca26b38f3dfdb",
}
MACHINES = {"x86_64": "amd64", "amd64": "amd64", "aarch64": "arm64", "arm64": "arm64"}


def target() -> Path:
    return Path(os.environ.get("YMIR_TEA_DIR") or Path.home() / ".local/bin") / "tea"


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else ""


def asset() -> str:
    key = f"{platform.system().lower()}-{MACHINES.get(platform.machine().lower(), '')}"
    return key if key in DIGESTS else ""


def install(key: str) -> None:
    url = f"{BASE}/v{VERSION}/tea-{VERSION}-{key}"
    dest = target()
    dest.parent.mkdir(parents=True, exist_ok=True)
    fresh = dest.with_name(".tea.new")
    with urllib.request.urlopen(url, timeout=300) as response:
        data = response.read()
    got = hashlib.sha256(data).hexdigest()
    if got != DIGESTS[key]:
        raise SystemExit(f"tea-ensure: checksum mismatch for {url}: {got} — nothing was installed")
    fresh.write_bytes(data)
    fresh.chmod(0o755)
    os.replace(fresh, dest)


def say(state: str, detail: str) -> None:
    print(f'prereq[1]{{name,state,detail}}:\n  "tea","{state}","{detail}"')


def main(argv: list[str]) -> int:
    if argv not in (["ensure"], ["status"]):
        print(__doc__)
        return 0 if argv in (["-h"], ["--help"]) else 2
    key, dest = asset(), target()
    if not key:
        say("unsupported", f"no pinned build for {platform.system()} {platform.machine()}")
        return 1
    if digest(dest) == DIGESTS[key]:
        say("present", f"{VERSION} at {dest}")
        return 0
    if argv == ["status"]:
        say("missing", "run: python3 bin/engine/tea_ensure.py ensure")
        return 1
    try:
        install(key)
        subprocess.run([str(dest), "--version"], capture_output=True, timeout=30, check=True)
    except (OSError, subprocess.SubprocessError) as error:
        say("failed", f"could not install {VERSION}: {error}")
        return 1
    say("installed", f"{VERSION} at {dest}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
