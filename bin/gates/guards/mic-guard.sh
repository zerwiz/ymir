#!/usr/bin/env bash
# mic-guard.sh — no Ymir recorder takes "the default microphone" (plan 353). When the default is a Bluetooth headset,
# opening it drops the headset into headset mode and the operator's music turns flat.
# card:
#   id: mic-guard
#   does: refuse a recorder that opens the default microphone
#   when: headset mode; a new recorder; microphone ward
#   run: bin/gates/guards/mic-guard.sh
#   effect: read
#   reason: no door chose or warded a microphone before plan 353
# end card
#
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'mic-guard.sh — refuse a recorder that opens the default microphone.'; exit 0 ;; esac; fi
#
#   mic-guard.sh [--repo <tree>]
#
# Refused: a `pw-record` / `parecord` / `arecord` call that names no input (--target, --device, -D, PULSE_SOURCE,
# --monitor-stream), and a `getUserMedia({…})` call outside apps/*/src/services/mic.ts (use openMic()).
# A line whose input is set elsewhere says why: `# mic-ok: <reason>`.
# Exit: 0 clean · 1 refused · 2 usage
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
_t="$(python3 -I "$(dirname "${BASH_SOURCE[0]}")/target.py" "$ROOT" "$@")" || exit 2; eval "$_t"
if [ -n "${1-}" ]; then printf 'error: unknown argument %s\nhelp: mic-guard.sh [--repo <tree>]\n' "$1" >&2; exit 2; fi

python3 - "$ROOT" <<'PY'
import os, re, sys

root = sys.argv[1]
SHELL = re.compile(r'(?:^|[\s;&|(])(?:pw-record|parecord|arecord)\s+["\']?-')
LIST = re.compile(r'\[\s*["\'](?:pw-record|parecord|arecord)["\']')
NAMED = re.compile(r'--target|--device|(?<![\w-])-D\s|PULSE_SOURCE|--monitor-stream|mic-ok:')
GUM = re.compile(r'getUserMedia\s*\(\s*\{')
SKIP = {"node_modules", "dist", "build", "tests", "test", "__pycache__", ".git"}
bad = []
for top in ("bin", "apps", "systems", "tools", ".agents/backend", ".pi/extensions"):
    for base, dirs, names in os.walk(os.path.join(root, top)):
        dirs[:] = [d for d in dirs if d not in SKIP]
        for name in names:
            if not name.endswith((".sh", ".py", ".ts", ".tsx", ".js", ".mjs", ".cjs")):
                continue
            path = os.path.join(base, name)
            rel = os.path.relpath(path, root)
            if ".test." in name or rel == "bin/gates/guards/mic-guard.sh":
                continue
            try:
                lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
            except OSError:
                continue
            browser = not name.endswith((".sh", ".py"))
            for n, line in enumerate(lines, 1):
                if line.lstrip().startswith(("#", "//", "*", "/*")):
                    continue
                if (SHELL.search(line) or LIST.search(line)) and not NAMED.search(line):
                    bad.append(f"{rel}:{n}: a recorder that names no input — record from \"$(bin/voice/mic-pick.sh)\"")
                if browser and GUM.search(line) and not rel.endswith("src/services/mic.ts"):
                    bad.append(f"{rel}:{n}: getUserMedia outside the helper — use openMic() from src/services/mic.ts")
for b in bad:
    print(f"mic-guard: {b}")
if bad:
    print("mic-guard: refused — a Bluetooth headset would be dropped into headset mode (plan 353)")
    sys.exit(1)
print("mic-guard: ok")
PY
