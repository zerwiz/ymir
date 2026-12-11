#!/usr/bin/env python3
# card:
#   id: fleet-canary-launch
#   does: find this seat's Elixir and run the canary
#   when: called by bin/canary/canary.sh
#   run: python3 bin/canary/canary.py probes
#   effect: write, network
# end card
"""canary.py — find this seat's Elixir and hand the verb to `mix canary` (systems/canary).

  canary.py once [--no-deliver] [--quiet-alert] | probes | run
"""
import os
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def main(argv: list[str]) -> int:
    if argv[:1] in ([], ["-h"], ["--help"]):
        print(__doc__)
        return 0 if argv else 2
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
    os.chdir(ROOT / "systems/canary")
    os.execve(mix, [mix, "canary", *argv], env)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
