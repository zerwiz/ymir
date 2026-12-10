#!/usr/bin/env bash
# syn-cd-pretool-check.sh - PreToolUse seatbelt for directory-changing commands.
#
# Sýn guards the working directory: a `cd` that climbs with `..` and lands outside every place
# work lives (the user's home, the checkout, the temp and mount folders) is refused. It judges the
# RESOLVED target. Until 2026-12-10 it matched the command's text, and refused 318 honest commands.
# Owner: plan 29 (memory/plans/core/29-brokk-distro-runtime.md).
#
# Usage: syn-cd-pretool-check.sh --command <bash command>
# Exit:  0 = allow, 2 = block (stderr carries the reason)
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'syn-cd-pretool-check.sh - PreToolUse seatbelt for directory-changing commands.'; exit 0 ;; esac; fi
set -u

command_text=""
while [ $# -gt 0 ]; do
  case "$1" in
    --command) command_text=${2-}; shift 2 ;;
    *) shift ;;
  esac
done

case "$command_text" in *cd*..*) ;; *) exit 0 ;; esac
command -v python3 >/dev/null 2>&1 || exit 0
SYN_CD_ROOT="${CLAUDE_PROJECT_DIR:-$PWD}" python3 -I - "$command_text" <<'PY'
import os, shlex, sys

home = os.path.realpath(os.path.expanduser("~"))
places = [home, os.environ["SYN_CD_ROOT"], os.environ.get("TMPDIR") or "/tmp", "/tmp", "/var/tmp",
          "/run", "/mnt", "/media", "/Volumes", "/srv", "/opt"]
places = [os.path.realpath(p) for p in places if p]
try:
    lexer = shlex.shlex(sys.argv[1].replace("\n", " ; "), posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    words = list(lexer)
except ValueError:
    sys.exit(0)
here = os.getcwd()
at_start = True
for i, word in enumerate(words):
    if word and set(word) <= set(";&|()"):
        at_start = True
        continue
    if at_start and word == "cd" and i + 1 < len(words):
        target = os.path.expanduser(words[i + 1])
        if "$" not in target and "`" not in target and not target.startswith("-"):
            landed = os.path.realpath(os.path.join(here, target))
            climbs = ".." in target.split("/")
            if climbs and not any(landed == p or landed.startswith(p + os.sep) for p in places):
                print("denied: refusing a cd that escapes the Brokk home (it lands in %s)" % landed,
                      file=sys.stderr)
                sys.exit(2)
            here = landed
    at_start = False
PY
