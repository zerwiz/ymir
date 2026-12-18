#!/usr/bin/env bash
# state-link.sh — seat a missing checkout link, never replace an existing entry.
# card:
#   id: state-link
#   does: check the shared state directory and create missing checkout links
#   when: start a session, install or update the runtime
#   run: bin/vault/state-link.sh --check --pin .
#   effect: write, operator
#   test: bin/vault/tests/test_state_link.sh
# end card
set -euo pipefail
usage() { echo 'state-link.sh [--check] [--pin] [--ref COMMIT] TREE ...'; }
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
check=0; pin=0; ref=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --check) check=1 ;;
    --pin) pin=1 ;;
    --ref) shift; ref="${1:?missing commit}" ;;
    -v|-V|--version) echo 'state-link 1.0.0'; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    -*) usage >&2; exit 2 ;;
    *) break ;;
  esac
  shift
done
[ "$#" -gt 0 ] || { usage >&2; exit 2; }
. "$here/hoard-lib.sh"
hoard_state_dir target
if [ "$pin" = 1 ]; then
  . "$here/../pi/arm-pin-lib.sh"
  arm_pin_dir runtime
  if [ -n "$runtime" ] && { [ -e "$runtime" ] || [ -L "$runtime" ]; }; then
    set -- "$@" "$runtime"
  fi
fi
# An ignored link may be overwritten by checkout or reset. Inspect the incoming tree first.
if [ -n "$ref" ]; then
  tracked="$(git -C "$1" ls-tree --name-only "$ref" -- state)"
  if [ -n "$tracked" ]; then
    echo "state-link: refusing $ref because it tracks state" >&2
    exit 1
  fi
fi
umask 077
exec python3 - "$check" "$target" "$@" <<'PY'
import os
import sys
from pathlib import Path


def ensure():
    check = sys.argv[1] == "1"
    target = Path(sys.argv[2]).expanduser()
    if not target.is_absolute():
        raise ValueError("the configured state directory must be absolute")
    roots = {Path(arg).resolve(strict=True) for arg in sys.argv[3:]}
    real = target.resolve()
    for root in roots:
        if not root.is_dir() or root == root.parent:
            raise ValueError(f"invalid checkout {root}")
        if root == real or root in real.parents or real in root.parents:
            raise ValueError(f"unsafe state directory {target} for {root}")
    if target.is_symlink() and not target.exists():
        raise ValueError(f"broken state directory link {target}")
    # Preflight every checkout before creating anything. Relative and indirect
    # links are valid only when they lead to the configured directory.
    links = [root / "state" for root in roots]
    for link in links:
        if link.is_symlink():
            if link.resolve() != real:
                raise ValueError(f"{link} points elsewhere (expected {target})")
        elif link.exists() or check:
            raise ValueError(f"{link} is not a link to {target}")
    if not check:
        target.mkdir(parents=True, exist_ok=True)
    if not target.is_dir() or target.resolve(strict=True) != real:
        raise ValueError(f"invalid state directory {target}")
    for link in links:
        if not check and not link.is_symlink():
            try:
                # A concurrent start can win. Never unlink, rename or follow a directory.
                link.symlink_to(target, target_is_directory=True)
            except FileExistsError:
                pass
        if not link.is_symlink() or not link.samefile(target):
            raise ValueError(f"{link} must resolve to {target}")


try:
    ensure()
except (OSError, RuntimeError, ValueError) as error:
    sys.exit(f"state-link: {error}. Check the configured home and back up conflicting entries before reconciling them.")
PY
