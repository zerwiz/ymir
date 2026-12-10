#!/usr/bin/env python3
# card:
#   id: elixir-ensure
#   does: install the pinned, checksum-verified Erlang and Elixir user-locally
#   when: install elixir; the canary says there is no Elixir
#   run: python3 bin/engine/elixir_ensure.py ensure
#   effect: write, network
# end card
"""elixir_ensure.py — Erlang/OTP and Elixir for the plane (plan 392), user-local, no sudo.

  elixir_ensure.py ensure     install the pinned versions when this seat has no usable Elixir
  elixir_ensure.py status     say what this seat has; change nothing

Official prebuilt archives from builds.hex.pm, each checked against a pinned SHA-256 before it is
unpacked, into ~/.local/share/ymir/toolchain ($YMIR_TOOLCHAIN_DIR). The prebuilt Erlang is for Linux
x86_64; elsewhere install Elixir 1.18+ with the system's package manager and this reports it.
Exit: 0 usable Elixir · 1 none · 2 usage.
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
import zipfile
from pathlib import Path

OTP = ("https://builds.hex.pm/builds/otp/ubuntu-24.04/OTP-27.3.4.9.tar.gz",
       "a9864f486e575e5e1c8e507641168bc31dbb43d7cfa8e124d5e8b67a6f6248d2")
ELIXIR = ("https://builds.hex.pm/builds/elixir/v1.18.6-otp-27.zip",
          "a116bc251166815787fd9023b28533bae4059bb668cff767830506a211191e08")


def tools() -> Path:
    return Path(os.environ.get("YMIR_TOOLCHAIN_DIR") or Path.home() / ".local/share/ymir/toolchain")


def search_path() -> str:
    local = [str(tools() / d) for d in ("elixir/bin", "otp/bin")]
    return os.pathsep.join(local + [os.environ.get("PATH", "")])


def usable() -> str:
    """The Elixir version that can run the plane (1.18+, with inets and ssl), else ''."""
    elixir = shutil.which("elixir", path=search_path())
    if not elixir:
        return ""
    probe = ("{:ok, _} = Application.ensure_all_started(:inets); "
             "{:ok, _} = Application.ensure_all_started(:ssl); "
             'true = Version.match?(System.version(), ">= 1.18.0"); IO.write(System.version())')
    try:
        got = subprocess.run([elixir, "-e", probe], capture_output=True, text=True, timeout=60,
                             env={**os.environ, "PATH": search_path()})
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return got.stdout.strip() if got.returncode == 0 else ""


def fetch(url: str, digest: str, into: Path) -> Path:
    target = into / url.rsplit("/", 1)[1]
    with urllib.request.urlopen(url, timeout=300) as response, open(target, "wb") as out:
        shutil.copyfileobj(response, out)
    got = hashlib.sha256(target.read_bytes()).hexdigest()
    if got != digest:
        raise SystemExit(f"elixir-ensure: checksum mismatch for {url}: {got} — nothing was installed")
    return target


def install() -> None:
    if platform.system() != "Linux" or platform.machine() not in ("x86_64", "AMD64"):
        raise SystemExit("elixir-ensure: no prebuilt Erlang for this platform — install Elixir 1.18+ "
                         "with the system's package manager")
    root = tools()
    root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as scratch:
        scratch = Path(scratch)
        otp_archive = fetch(*OTP, scratch)
        elixir_archive = fetch(*ELIXIR, scratch)
        unpacked = scratch / "otp"
        with tarfile.open(otp_archive) as tar:
            tar.extractall(unpacked, filter="tar")
        (top,) = list(unpacked.iterdir())
        shutil.rmtree(root / "otp", ignore_errors=True)
        shutil.move(str(top), root / "otp")
        subprocess.run(["./Install", "-minimal", str(root / "otp")], cwd=root / "otp", check=True,
                       stdout=subprocess.DEVNULL)
        shutil.rmtree(root / "elixir", ignore_errors=True)
        with zipfile.ZipFile(elixir_archive) as z:
            z.extractall(root / "elixir")
        # zipfile drops the executable bit
        for tool in (root / "elixir/bin").iterdir():
            tool.chmod(0o755)


def say(state: str, detail: str) -> None:
    print(f'prereq[1]{{name,state,detail}}:\n  "elixir","{state}","{detail}"')


def main(argv: list[str]) -> int:
    if argv not in (["ensure"], ["status"]):
        print(__doc__)
        return 0 if argv in (["-h"], ["--help"]) else 2
    version = usable()
    if version:
        say("present", f"Elixir {version}")
        return 0
    if argv == ["status"]:
        say("missing", "run: python3 bin/engine/elixir_ensure.py ensure")
        return 1
    install()
    version = usable()
    say("installed" if version else "failed", f"Elixir {version}" if version else "installed but it does not start")
    return 0 if version else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
