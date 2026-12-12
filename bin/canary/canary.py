#!/usr/bin/env python3
# card:
#   id: fleet-canary-launch
#   does: find this seat's Elixir and run the canary
#   when: called by bin/canary/canary.sh
#   run: python3 bin/canary/canary.py probes
#   effect: write, network
# end card
"""canary.py — find this seat's Elixir and the plane's canary, and hand the verb to `mix canary`.

  canary.py once [--no-deliver] [--quiet-alert] | probes | run
  canary.py where                                 print the canary's folder, or say why there is none

The canary moved into the plane (zerwiz/ymir-plane, apps/canary) with its history, 2026-12-12 (plan 259 §15.16).
Ymir keeps this shim and the install: the plane is found by bin/apps/app-path.sh (a developer's
YMIR_APP_YMIR_PLANE_DIR, else the installed app), and installed by bin/apps/apps.sh install ymir-plane.
"""
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def canary_dir() -> Path | None:
    """The plane's apps/canary on this seat, through the app resolver; None when the plane is not installed."""
    out = subprocess.run(["bash", str(ROOT / "bin/apps/app-path.sh"), "ymir-plane"], capture_output=True, text=True)
    plane = out.stdout.strip()
    if out.returncode == 0 and plane and (Path(plane) / "apps/canary/mix.exs").is_file():
        return Path(plane) / "apps/canary"
    return None


def main(argv: list[str]) -> int:
    if argv[:1] in ([], ["-h"], ["--help"]):
        print(__doc__)
        return 0 if argv else 2
    where = canary_dir()
    if where is None:
        print("canary: the plane is not installed on this seat — run: bin/apps/apps.sh install ymir-plane",
              file=sys.stderr)
        return 1
    if argv[:1] == ["where"]:
        print(where)
        return 0
    tools = Path(os.environ.get("YMIR_TOOLCHAIN_DIR") or Path.home() / ".local/share/ymir/toolchain")
    env = dict(os.environ)
    local = [str(tools / d) for d in ("elixir/bin", "otp/bin") if (tools / d).is_dir()]
    # a systemd user unit's PATH is bare: herdr and the harnesses live in the user's own bins, and without
    # them every dispatch the canary drives fails on a seat whose arm is perfectly well
    user = [str(Path.home() / d) for d in (".local/bin", ".bun/bin", ".npm-global/bin", ".pi/agent/bin")]
    env["PATH"] = os.pathsep.join(local + [env.get("PATH", "")] + [d for d in user if os.path.isdir(d)])
    mix = shutil.which("mix", path=env["PATH"])
    if not mix:
        print("canary: no Elixir on this seat — run: python3 bin/engine/elixir_ensure.py ensure", file=sys.stderr)
        return 1
    # the pinned runtime is replaced on update and may be read-only: the build lives in the cache
    cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "ymir/canary" / ROOT.name
    env.setdefault("MIX_BUILD_ROOT", str(cache))
    env.setdefault("YMIR_CANARY_ROOT", str(ROOT))
    os.chdir(where)
    os.execve(mix, [mix, "canary", *argv], env)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
