#!/usr/bin/env bash
# card:
#   id: add-all-guard
#   does: refuse a bare `git add -A`/`-a` in a bin/ script that is not a test (P-0124 rescue leak, plan 440)
#   when: pre-push or CI; a script stages the whole tree without a pathspec
#   run: bin/gates/guards/add-all-guard.sh
#   effect: read
#   test: bin/gates/tests/test_add_all_guard.sh
# end card
# add-all-guard.sh — a rescue or door that stages the whole working tree can push held-back secrets.
# Every `git add -A`/`-a` in a non-test bin/ script must carry an explicit pathspec (`-- <paths>`
# or a named path), never sweep the tree. Tests and generated INDEX files are exempt.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'add-all-guard.sh — card: id: add-all-guard does: refuse a bare `git add -A`/`-a` in a bin/ script that is not a test (P-0124 rescue leak, plan 440) when: pre-p…'; exit 0 ;; esac; fi
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
CODE="$ROOT"
_t="$(python3 -I "$(dirname "${BASH_SOURCE[0]}")/target.py" "$ROOT" "$@")" || exit 2; eval "$_t"

python3 - "$ROOT" <<'PY'
import re, subprocess, sys
root = sys.argv[1]
try:
    out = subprocess.check_output(["git", "-C", root, "ls-files", "bin"], text=True)
except Exception:
    sys.exit(0)
pat = re.compile(r"\bgit\s+add\s+(?:-A|-a)\b(.*)")
hits = []
for rel in out.splitlines():
    if not rel.endswith((".sh", ".py")) or "/tests/" in rel or re.search(r"(^|/)test_[^/]*$", rel):
        continue
    if rel.endswith(".md"):
        continue
    try:
        src = open(f"{root}/{rel}", encoding="utf-8", errors="replace").read()
    except OSError:
        continue
    lines = src.splitlines()
    skip_lines = set()
    if rel.endswith(".py"):
        import io, tokenize
        try:
            for tok in tokenize.generate_tokens(io.StringIO(src).readline):
                if tok.type in (tokenize.STRING, tokenize.COMMENT):
                    skip_lines.update(range(tok.start[0], tok.end[0] + 1))
        except Exception:
            pass
    for n, line in enumerate(lines, 1):
        if n in skip_lines or line.lstrip().startswith("#"):
            continue
        m = pat.search(line)
        if not m:
            continue
        rest = m.group(1).strip()
        # An explicit pathspec is the fix: `-- paths` or a named path that is not an option.
        if re.search(r"(^|\s)--(\s|$)", " " + rest) or re.match(r"^[^-;\s&|)]", rest):
            continue
        hits.append((rel, n, line.strip()[:160]))
for rel, n, line in hits:
    print(f'{rel}:{n}: bare git add -A/-a sweeps the whole working tree — name the paths (P-0124)')
if hits:
    print("add-all-guard: blocked — add named paths, or `-- <paths>`, to git add", file=sys.stderr)
    sys.exit(1)
print('add-all-guard[1]{gate,result}:\n  "add-all","clean — no bare git add -A/-a in bin/"')
PY
