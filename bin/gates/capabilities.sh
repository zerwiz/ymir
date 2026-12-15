#!/usr/bin/env bash

# A GENERATED FILE MUST BE A FUNCTION OF CONTENT ALONE (0.1.94/0.1.95/0.1.97 — three
# reproducibility bugs, all ordering or collation). LC_ALL=C pins the collation of git's
# output, of `sort`, and of grep's character classes; under a UTF-8 locale the same tree
# rendered a different register, which is why CI kept calling a current file stale.

# card:
#   id: capability-find
#   does: search the capability cards by intent and keep the register
#   when: is there already a tool for this; find a capability; which script does this job
#   run: bin/gates/capabilities.sh find "<words>"
#   effect: read
#   test: bin/gates/tests/test_capability_cards.sh
#   mcp: ymir_capability
# end card
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'capabilities.sh — search the capability cards by intent and keep the register.'; exit 0 ;; esac; fi
export LC_ALL=C
# capabilities.sh — THE register: what Ymir can do, and the door a caller should use.
#
# WHY (2026-10-01): *"an agent with no tool for a job goes and grabs a random script"*, and of 390
# doors **207** are named where an agent reads them and **185** are exercised by a test — while
# NOTHING maps a JOB to a DOOR. This is the map, and it is GENERATED from what exists, so it
# cannot drift from the tree the way a hand-written register did (twice, in one evening).
#
#   bin/gates/capabilities.sh            # write .agents/assets/agents/capabilities.md
#   bin/gates/capabilities.sh --check    # fail when the register is stale or a card is malformed (wired into ci-verify)
#   bin/gates/capabilities.sh find "<words>"        # the capability cards, searched by intent
#   bin/gates/capabilities.sh cards|audit|before-write <path>   # see bin/gates/capability_cards.py
set -uo pipefail

# Walk UP until we find the repo, rather than assuming one level. `bin/gates/capabilities.sh` and
# `bin/gates/capabilities.sh` BOTH have to work, and the difference is depth — a fixed `..`
# made the nested copy resolve ROOT to `bin/`, so it looked for `bin/*.sh` inside `bin/`,
# found nothing, and rendered a 2-row register over a 400-door house. Nesting must not be able
# to blind the index. (2026-10-04)
_root() {
  local d; d="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  while [ "$d" != "/" ]; do
    [ -d "$d/.pi" ] && [ -d "$d/RULES" ] && { printf '%s' "$d"; return 0; }
    d="$(dirname "$d")"
  done
  printf '%s' "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
}
CODE="$(_root)"          # the cards engine and schema are THIS door's, never the judged repository's
ROOT="$CODE"
# --root DIR: judge another checkout, reading its cards while the engine stays in this tree.
_args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2-}"; shift 2 ;;
    --root=*) ROOT="${1#--root=}"; shift ;;
    *) _args+=("$1"); shift ;;
  esac
done
set -- "${_args[@]+"${_args[@]}"}"
cd "$ROOT" || exit 2
# THE CARDS (plan 385): the same door answers "what already does this job?". The card verbs are read
# live from the scripts, so they run before any of the register's own work.
case "${1:-}" in
  find|cards|audit|before-write) YMIR_CARDS_ROOT="$ROOT" exec python3 "$CODE/bin/gates/capability_cards.py" "$@" ;;
  --check) YMIR_CARDS_ROOT="$ROOT" python3 "$CODE/bin/gates/capability_cards.py" check || exit 1 ;;
esac
OUT=".agents/assets/agents/capabilities.md"
MODE="${1:-write}"

# ONE PROCESS, NOT ONE PER DOOR OR MODULE (plan 448, P-0163). This used to fork a shell for every
# door row (basename/sed/grep/cut/printf) and a python3 for every runtime module: 17,233 processes
# and a 463%-of-a-core burst on every pre-push. The register is content in, content out, so one
# Python pass renders the same bytes with no process per item. The fork budget is measured by
# bin/gates/forkcount.sh and config/fork-budget.yaml.
python3 - "$ROOT" "$CODE" "$OUT" "$MODE" <<'PY'
import ast, csv, os, re, subprocess, sys
from pathlib import Path

ROOT, CODE, OUT, MODE = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], sys.argv[4]


def git(*args):
    r = subprocess.run(["git", "-c", "safe.directory=*", "-C", str(ROOT), *args], capture_output=True)
    if r.returncode != 0:
        return []
    return [p for p in r.stdout.decode(errors="replace").splitlines() if p]


def read_text(path):
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


# THE REGISTER IS A TREE (plan 211): bin/README.md is a front door of FOLDERS now, and the rows
# live in bin/INDEX.md and bin/<folder>/INDEX.md. Reading only the front door would find no rows.
inventory = {}
index_files = []
if (ROOT / "bin/INDEX.md").exists():
    index_files.append(ROOT / "bin/INDEX.md")
if (ROOT / "bin").is_dir():
    index_files += sorted((ROOT / "bin").glob("*/INDEX.md"))
for path in index_files:
    try:
        handle = open(path, encoding="utf-8", errors="replace")
    except OSError:
        continue
    for row in csv.reader(handle):
        if len(row) < 4:
            continue
        name = row[0].strip().strip('"')
        if name.endswith((".sh", ".py")):
            inventory[name] = row[3].strip().strip('"')

# NAMING: the answer is whether a door's name is mentioned anywhere in the skill naming files.
naming_files = []
for pat in (".agents/skills/*/SKILL.md", ".agents/skills/*/assets/*.md", "AGENTS.md"):
    naming_files += git("ls-files", pat)
naming_blob = b""
for rel in naming_files:
    f = ROOT / rel
    if f.is_file():
        try:
            naming_blob += f.read_bytes() + b"\n"
        except OSError:
            pass

# TRACKED, once. Compiled artefacts are not evidence; everything a verdict rests on is in the commit.
agent_tests = git("ls-files", ".agents/tests/*")
if not agent_tests:
    print("capabilities: git ls-files returned NOTHING — verdicts would all read 'no'.", file=sys.stderr)
    print("  (on CI this is usually git's dubious-ownership refusal; safe.directory is set, so check git works here)", file=sys.stderr)
py_tests = git("ls-files", "src/ymir_runtime/tests/*")
py_test_blob = b""
for rel in py_tests:
    f = ROOT / rel
    if f.is_file():
        try:
            py_test_blob += f.read_bytes() + b"\n"
        except OSError:
            pass

SKIP = {"inventory.sh", "capabilities.sh", "queue.sh", "update-notes.sh", "verify-seat.sh"}
doors = []
for root, dirs, files in os.walk(ROOT / "bin"):
    dirs.sort()
    rel_dir = os.path.relpath(root, ROOT / "bin")
    if rel_dir.startswith(".git") or rel_dir.startswith("collab/kit") or rel_dir.startswith("gates/checks.d"):
        continue
    for name in files:
        if not name.endswith(".sh"):
            continue
        rel = os.path.relpath(os.path.join(root, name), ROOT).replace(os.sep, "/")
        doors.append(rel)
doors.sort(key=lambda s: s.encode())

fragments = {}
frag_folders = []
for rel in doors:
    n = os.path.basename(rel)
    if n in SKIP:
        continue
    job = b""
    lines = read_text(ROOT / rel).splitlines()[1:12]
    for line in lines:
        if line.startswith("#"):
            job = re.sub(rb"^# ?", b"", line.encode("utf-8"))[:72]
            # truncate on a character boundary: cut in the middle of a multibyte char on this 72-byte cut
            job = job.decode("utf-8", errors="ignore").encode("utf-8")
            break
    if not job:
        job = b"(no header line)"
    verdict_value = inventory.get(n, "")
    tested = verdict_value in ("tested", "wired")
    named = n.encode() in naming_blob
    v = "uncalled"
    if tested:
        v = "tested"
    if named:
        v = v + "+named"
    d = "keep (a human or a cron row must run it)"
    if not tested and not named:
        d = "**decide** — unnamed and untested: move it to src/ or hodd/reference/ (Rule 11), never delete"
    parts = rel.split("/")
    folder = parts[1] if len(parts) > 2 else "root"
    if folder not in fragments:
        fragments[folder] = (
            f"# `bin/{folder}/` — the capabilities of this folder\n\n"
            "**Generated by `bin/gates/capabilities.sh`. Do not hand-edit.** One row per door: what it does, whether anything exercises it, and what to do with it.\n\n"
            "| door | the job | verdict | tech decision |\n|---|---|---|---|\n\n"
            "## CHANGE LOG\n\n"
            "- **generated $FRAG_STAMP** — rows for this folder, from the tree, by bin/gates/capabilities.sh.\n"
        ).encode("utf-8")
    fragments[folder] += b"| " + n.encode("utf-8") + b" | " + job + b" | " + v.encode("utf-8") + b" | " + d.encode("utf-8") + b" |\n"
    frag_folders.append(folder)

folders = sorted(set(frag_folders))

HEAD = '''# What Ymir can do — the capability register

**GENERATED by `bin/gates/capabilities.sh`. Do not hand-edit: run it, and commit the result.**
`bin/gates/capabilities.sh --check` fails when this file and the tree disagree.

**The law this exists to enforce:** *if a job is not a row here, no agent may improvise a script
for it* — an unlisted job is an **open row**, not a new `bin/whatever.sh`. That is the answer to
the register becoming a to-do list twice, and to 390 doors with no name for the work.

## 1 · The doors, by the job they serve

'''

TEXT = HEAD
TEXT += ('surfaces[4]{surface,where}:\n'
         '  "shell doors","bin/<folder>/INDEX.md — one row per door, with its verdict"\n'
         '  "runtime modules","§1b below — src/ymir_runtime/*.py"\n'
         '  "skills",".agents/skills/* — named in the fragment that owns the job"\n'
         '  "Pi extension tools","§2 below — the shared registration lib"\n\n')
TEXT += ('**The rows live in the tree.** Each folder of `bin/` has its own fragment under\n'
         '`.agents/assets/agents/capabilities/`, generated in the same run, so a change in one folder\n'
         'rewrites one file instead of colliding with every other branch (plan 211).\n\n')
TEXT += f"capability_folders[{len(folders)}]{{folder,index}}:\n"
for fold in folders:
    TEXT += f'  "{fold}",".agents/assets/agents/capabilities/{fold}.md"\n'
TEXT += "\n## 1b · The engine — src/ymir_runtime/*.py (the part a bin-only register skipped)\n\n"
TEXT += "| module | what it owns | tested | reachable from a door |\n|---|---|---|---|\n"

# ONE ANSWER for the whole engine, not one grep per module.
reach = "no"
bin_dir = ROOT / "bin"
if bin_dir.is_dir():
    for root, _dirs, files in os.walk(bin_dir):
        if reach == "yes (bin/ imports the engine)":
            break
        for name in files:
            try:
                if b"ymir_runtime" in Path(root, name).read_bytes():
                    reach = "yes (bin/ imports the engine)"
                    break
            except OSError:
                pass

modules = []
src = ROOT / "src" / "ymir_runtime"
if src.is_dir():
    for root, dirs, files in os.walk(src):
        dirs.sort()
        for name in files:
            if name.endswith(".py") and name != "__init__.py":
                modules.append(Path(root, name))
modules.sort(key=lambda p: str(p).encode())
for f in modules:
    m = f.stem
    try:
        t = ast.parse(read_text(f))
        d = ast.get_docstring(t) or ""
        owns = " ".join(d.strip().splitlines()[:1])[:70] if d else "(no docstring)"
    except Exception:
        owns = "(unreadable)"
    relf = str(f.relative_to(ROOT)).replace(os.sep, "/")
    tested = "no"
    if re.search(r"(^|/)test_[^/]*\.py$", relf) or relf.endswith("_test.py") or "/tests/" in f"/{relf}":
        tested = "yes"
    if tested == "no" and m.encode() in py_test_blob:
        tested = "yes"
    TEXT += f"| `{m}` | {owns} | {tested} | {reach} |\n"

ext_file = ROOT / ".pi/shared/extensions/ymirhome.ts"
ext_tools = ""
if ext_file.is_file():
    names = sorted(set(re.findall(r'name: "([a-z_]+)"', read_text(ext_file))))
    ext_tools = "".join(f"- `{t}`\n" for t in names)
TEXT += "\n## 2 · The extension's own tools (registered once, by the door)\n\n" + ext_tools + "\n"
TEXT += '''
## 2 · The extension's own tools (registered once, by the door)



**One tool, ONE registration.** Another extension imports the shared lib; it never re-registers
a tool another already registers (plan 66 Part 8, register §12).

## 3 · The uncovered jobs — where a new script would otherwise appear

Anything **uncalled** in §1 is a job with no door an agent can find. Two honest answers, never a
third:
1. **it is a real capability** → add a row here with its door and its tech decision, or
2. **it is retired** → move the file to `hodd/reference/` and say why (Rule 11).

## 4 · The rule for new work

```
one_capability[4]{rule,means}:
  "one name","a capability has ONE name and ONE door; two doors is a bug the seat check names"
  "thin doors","the door calls bin/ so a human and a cron row run the same thing"
  "state before content","a door may be 1 line; anything with parsing or state moves to src/"
  "no unlisted scripts","a new bin/*.sh needs a row here, or it does not ship"
```

## CHANGE LOG

- Generated by `bin/gates/capabilities.sh` on every run; the rows above are the tree's, so the history is git's. The heading is written here so the review judge's change-log rule and the staleness check agree (2026-11-20).
'''


def quote_rows(text):
    return sum(1 for line in text.splitlines() if line.startswith('  "'))


def table_rows(text):
    return sum(1 for line in text.splitlines() if line.startswith('| '))


out_path = ROOT / OUT
if MODE == "--check":
    tracked = subprocess.run(["git", "-c", "safe.directory=*", "-C", str(ROOT), "ls-files", "--error-unmatch", OUT],
                             capture_output=True).returncode == 0
    if not tracked:
        print(f"capabilities --check: built, not versioned — the register renders from the tree ({quote_rows(TEXT)} folder rows)")
        raise SystemExit(0)
    if not out_path.is_file() or read_text(out_path) != TEXT:
        print(f"capabilities --check: {OUT} is STALE — run bin/gates/capabilities.sh", file=sys.stderr)
        print("capabilities_check[2]{diff,first_lines}:", file=sys.stderr)
        import difflib
        old = read_text(out_path).splitlines(keepends=True) if out_path.is_file() else []
        diff = list(difflib.unified_diff(old, TEXT.splitlines(keepends=True), fromfile=OUT, tofile=OUT))
        for line in diff[:12]:
            print("  " + line.rstrip("\n"), file=sys.stderr)
        print("  (if the diff is only counts or verdicts, the cause is usually an input CI does not have — a vault file, an untracked skill, a .pyc)", file=sys.stderr)
        raise SystemExit(1)
    print(f"capabilities --check: current ({table_rows(read_text(out_path))} door rows)")
    raise SystemExit(0)

frag_dir = ROOT / ".agents/assets/agents/capabilities"
frag_dir.mkdir(parents=True, exist_ok=True)
for old in frag_dir.glob("*.md"):
    if old.stem not in fragments:
        old.unlink()
for folder, body in fragments.items():
    (frag_dir / f"{folder}.md").write_bytes(body)
out_path.parent.mkdir(parents=True, exist_ok=True)
out_path.write_text(TEXT, encoding="utf-8")
print(f"wrote {OUT} + {len(fragments)} fragment(s) — {quote_rows(TEXT)} folder row(s)")
PY
