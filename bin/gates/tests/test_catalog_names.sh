#!/usr/bin/env bash
# test_catalog_names.sh — every model named in a live config is one this seat's catalogue
# serves; an unknown name is refused at the door with the nearest listed model named (plan 437).
#
#   test_catalog_names.sh             self-test with a stub catalogue, then scan this seat's configs
#   test_catalog_names.sh --scan-only scan the configs under YMIR_HOME (a test hook)
#
# The scan reads the machine's own config shelf (<home>/config): agents.yaml, agents.<host>.yaml,
# logretta-stack.yaml and permissions.yaml. Comments are ignored; a bare Claude alias (opus,
# sonnet, haiku, fable, claude-*) is judged by the allow-list, and a provider/model token must be
# listed by bin/model/catalog.sh. A seat with no catalogue or no config is a clean SKIP, never a
# false red. Exit: 0 every name is served · 1 a name the catalogue lacks · 2 usage.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'test_catalog_names.sh — every model in a live config is one this seat serves (plan 437).'; exit 0 ;; esac; fi
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
CATALOG="$ROOT/bin/model/catalog.sh"

if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _c in "$ROOT/bin/vault/hoard-lib.sh" "$ROOT/../vault/hoard-lib.sh"; do
    [ -r "$_c" ] && { . "$_c"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _c
fi
HOME_DIR=""
if command -v ymir_home_root >/dev/null 2>&1; then ymir_home_root HOME_DIR 2>/dev/null || true; fi
[ -n "$HOME_DIR" ] || HOME_DIR="${YMIR_HOME:-}"
[ -n "$HOME_DIR" ] || { printf 'catalog_names[1]{state,reason}:\n  "SKIP","no home resolved — nothing to scan"\n'; exit 0; }
CFG="$HOME_DIR/config"
[ -d "$CFG" ] || { printf 'catalog_names[1]{state,reason}:\n  "SKIP","no config shelf at %s"\n' "$CFG"; exit 0; }

scan() {
  local catfile="$1"; shift
  local allowfile="$CFG/models-allowed.yaml"
  python3 - "$catfile" "$allowfile" "$HOME_DIR" "$@" <<'PY'
import difflib, fnmatch, os, re, sys
catfile, allowfile, home, *files = sys.argv[1:]
tokens = []
for line in open(catfile, encoding="utf-8", errors="replace"):
    p = line.split('","')
    if len(p) >= 2 and line.startswith('  "'):
        prov = p[0].strip().lstrip('"')
        mod = p[1].rstrip('",')
        tokens.append(f"{prov}/{mod}")
allowed = []
try:
    for line in open(allowfile, encoding="utf-8", errors="replace"):
        s = line.split('#', 1)[0].strip()
        if s.startswith('- '):
            v = s[2:].strip().strip('"\'')
            if v:
                allowed.append(v)
except OSError:
    pass
def claude_allowed(value):
    v = value
    if v.startswith("anthropic/"):
        v = "claude/" + v.split("/", 1)[1]
    if v in ("opus", "sonnet", "haiku", "fable") or v.startswith("claude-"):
        # an alias or bare id: allowed when the allow-list names the claude family
        return any(a.startswith("claude/") for a in allowed) or not allowed
    return any(fnmatch.fnmatch(v, a) for a in allowed)
candidates = tokens + [("anthropic/" + a.split("/",1)[1]) for a in allowed if a.startswith("claude/")] + list(allowed)
def nearest(want):
    c = [x for x in candidates if x and "*" not in x]
    if not c:
        return ""
    return difflib.get_close_matches(want, c, n=1, cutoff=0.0)[0] if c else ""
found = []
for path in files:
    try:
        lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
    except OSError:
        continue
    for n, raw in enumerate(lines, 1):
        line = raw.split("#", 1)[0]
        for m in re.finditer(r'(?:^|\{|,|\s)(?:default_model|model)\s*:\s*["\']?([^"\',}\s]+)', line):
            val = m.group(1).strip()
            if not val or val == "default" or any(ch in val for ch in "<*${}"):
                continue
            scope = os.path.basename(path)
            if val.startswith("claude/") or val.startswith("anthropic/") or val.startswith("claude-") \
               or val in ("opus", "sonnet", "haiku", "fable"):
                ok = claude_allowed(val)
            elif "/" in val:
                ok = val in tokens
            else:
                ok = False
            if not ok:
                found.append((path, n, val, nearest(val)))
if not found:
    print(f'catalog_names[1]{{state,configs}}:')
    print(f'  "ok","{len(files)} config file(s) scanned"')
    sys.exit(0)
print(f'catalog_names[{len(found)}]{{file,line,model,nearest}}:')
for path, n, val, near in found:
    print(f'  "{os.path.relpath(path, home)}","{n}","{val}","{near}"')
for path, n, val, near in found:
    print(f'error: {os.path.relpath(path, home)}:{n} names {val}, which this seat\'s catalogue lacks — nearest listed model: {near or "none"}', file=sys.stderr)
sys.exit(1)
PY
}

files=()
host="$(hostname -s 2>/dev/null || hostname 2>/dev/null || true)"
for f in "$CFG/agents.yaml" "$CFG/agents.${host}.yaml" "$CFG/logretta-stack.yaml" "$CFG/permissions.yaml"; do
  [ -r "$f" ] && files+=("$f")
done
if [ "${#files[@]}" -eq 0 ]; then
  printf 'catalog_names[1]{state,reason}:\n  "SKIP","no live config files in %s"\n' "$CFG"
  exit 0
fi
catfile="$(mktemp)"; trap 'rm -f "$catfile"' EXIT
if ! "$CATALOG" >"$catfile" 2>/dev/null || [ ! -s "$catfile" ]; then
  printf 'catalog_names[1]{state,reason}:\n  "SKIP","bin/model/catalog.sh answered no catalogue — not judging blind"\n'
  exit 0
fi

if [ "${1-}" = "--scan-only" ]; then
  scan "$catfile" "${files[@]}"
  exit $?
fi

# Self-test: a good catalogue + one bad name must fail and name the nearest listed model.
T="$(mktemp -d "${TMPDIR:-/tmp}/catalog-names.XXXXXX")"
selftest_rc=0
mkdir -p "$T/home/config"
cat >"$T/pi" <<'PI'
#!/usr/bin/env bash
if [ "${1-}" = "--list-models" ]; then
  printf 'provider model context max\nopencode-go deepseek-v4.1-flash 1M 384K\n'
elif [ "${1-}" = "--version" ]; then echo 1.0; fi
PI
chmod +x "$T/pi"
cat >"$T/home/config/models-allowed.yaml" <<'YAML'
version: 1
allow:
  - opencode-go/deepseek-v4.1-flash
  - claude/claude-sonnet-5-5
defaults: { claude: claude-sonnet-5-5 }
grants: []
YAML
cat >"$T/home/config/agents.yaml" <<'YAML'
version: 1
default_model: opencode-go/deepseek-v4.1-flash
agents:
  kvasir: { model: opencode-go/deepseek-v4.1-flash }
  forseti: { model: sonnet, harness: claude }
YAML
out="$(env YMIR_HOME="$T/home" PI_BIN="$T/pi" bash "$0" --scan-only 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok="ok" || { ok="FAIL"; selftest_rc=1; }
printf 'self_test[2]{case,state}:\n  "a valid config","%s"\n' "$ok"
cat >"$T/home/config/agents.yaml" <<'YAML'
version: 1
agents:
  kvasir: { model: opencode-go/deepseek-v4-pro }
YAML
out="$(env YMIR_HOME="$T/home" PI_BIN="$T/pi" bash "$0" --scan-only 2>&1)"; rc=$?
if [ "$rc" != 0 ] && printf '%s' "$out" | grep -q 'opencode-go/deepseek-v4.1-flash'; then
  printf '  "a bad name fails with the nearest","ok"\n'
else
  printf '  "a bad name fails with the nearest","FAIL"\n'
  printf '%s\n' "$out" >&2
  selftest_rc=1
fi
rm -rf "$T"

# Live scan of this seat's configs.
scan "$catfile" "${files[@]}" || selftest_rc=1
exit "$selftest_rc"
