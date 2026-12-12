#!/usr/bin/env bash
# lessons-guard.sh — the judge's recurring items, caught before the push instead of a round later.
#
# WHY (2026-12-10, the Allfather: "why don't we have learned how to merge and fix the issues accurately", then
# "Fix all problems"). Across that day's pull requests about two thirds of some thirty rework items were the same
# few mechanical faults, each found by a judge AFTER a push, CI and a review, and each costing a whole round:
#   model  — a model id or provider passed as a default in code (RULES/07-A): #1028 three rounds running;
#   port   — a new four-digit port (RULES/07-C): #1029;
#   fold   — a document carrying an appended, dated section or a section after its CHANGE LOG (RULES/06):
#            #1025 twice, #1029 twice;
#   register — a stale capability register after bin/ or a capability card changed: #1029, #1031, #1033.
# The repo-wide `config` gate (compliance-check.sh) reads shell, JSON and YAML only, so a Python or TypeScript
# default slipped past it; and widening it would turn main red on old debt. This ward judges ONLY THE LINES A
# BRANCH ADDS (against the merge base), so it holds new work to the rule and never blocks on the past.
#
# A line is waived in writing with `allow-model-literal: <why>` or `allow-port: <why>` on the line itself.
# Tests, `*.example` templates, docs/contract-history/ and RULES/ are exempt by intent.
#
# Usage:
#   lessons-guard.sh [--base <ref>] [--head <ref>]   # judge <head> (default HEAD) against its merge base with <base>
#                                                    # (default: $YMIR_GUARD_BASE, else origin/main). A judge on a
#                                                    # worktree of main passes --head origin/<branch>.
#
# Exit: 0 clean (or no base to judge against, said aloud) · 1 a finding · 2 usage.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' "lessons-guard.sh — the judge's recurring items, caught before the push instead of a round later."; exit 0 ;; esac; fi
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
_t="$(python3 -I "$(dirname "${BASH_SOURCE[0]}")/target.py" "$ROOT" "$@")" || exit 2; eval "$_t"
git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "lessons-guard: not inside a git working tree" >&2; exit 2; }
BASE="${YMIR_GUARD_BASE:-origin/main}"; HEAD_REF="HEAD"
while [ $# -gt 0 ]; do
  case "$1" in
    --base) BASE="${2:?--base needs a ref}"; shift 2 ;;
    --head) HEAD_REF="${2:?--head needs a ref}"; shift 2 ;;
    *) printf 'error: unknown flag %s\nhelp: lessons-guard.sh [--base <ref>] [--head <ref>]\n' "$1" >&2; exit 2 ;;
  esac
done
cd "$ROOT" || exit 2
MB="$(git merge-base "$HEAD_REF" "$BASE" 2>/dev/null)" || MB=""
if [ -z "$MB" ]; then
  printf 'lessons-guard[1]{state,why}:\n  "SKIP","no merge base with %s in this checkout — nothing to judge against"\n' "$BASE"
  exit 0
fi

python3 - "$MB" "$ROOT" "$HEAD_REF" <<'PY'
import re, subprocess, sys
mb, root, head = sys.argv[1], sys.argv[2], sys.argv[3]
at_head = subprocess.run(["git", "rev-parse", head], capture_output=True, text=True, cwd=root).stdout.strip() == \
          subprocess.run(["git", "rev-parse", "HEAD"], capture_output=True, text=True, cwd=root).stdout.strip()

def git(*a):
    return subprocess.run(["git", *a], capture_output=True, text=True, cwd=root).stdout

changed = [p for p in git("diff", "--name-only", "--diff-filter=AM", mb, head).splitlines() if p]
EXEMPT = re.compile(r"(^|/)(tests?|fixtures?)/|(^|/)test_[^/]*$|\.test\.[a-z]+$|\.example$|\.template$|"
                    r"^docs/contract-history/|^RULES/|(^|/)node_modules/|(^|/)dist/|(^|/)CHANGELOG")
CODE = re.compile(r"\.(py|ts|tsx|js|mjs|cjs|sh|bash)$")
PROVIDERS = r"(?:llama\.cpp|llamacpp|llama-swap|opencode-go|opencode|apodex|openrouter|lmstudio|ollama|anthropic|openai|deepseek|google|gemini)"
MODEL = re.compile(r"""["']""" + PROVIDERS + r"""/[A-Za-z0-9._@:+/-]+["']|["'](?:deepseek-v\d[\w.-]*|claude-(?:opus|sonnet|haiku|fable)-[\w.-]+|gpt-\d[\w.-]*|qwen\d[\w.-]*|kimi-k\d[\w.-]*|glm-\d[\w.-]*)["']""")
PORT = re.compile(r"""(?:\b[A-Za-z_]*PORT[A-Za-z_]*\b\s*(?:[:=]|:-|,)\s*["']?|--port[ =]["']?|\bport\s*=\s*)(\d{2,4})\b""")
findings, notes = [], []

def added_lines(path):
    out, n = [], 0
    for ln in git("diff", "-U0", mb, head, "--", path).splitlines():
        m = re.match(r"^@@ -\d+(?:,\d+)? \+(\d+)", ln)
        if m:
            n = int(m.group(1)); continue
        if ln.startswith("+") and not ln.startswith("+++"):
            out.append((n, ln[1:])); n += 1
    return out

_ports_seen = {}
def port_on_base(port):
    if port not in _ports_seen:
        r = subprocess.run(["git", "grep", "-q", "-w", "-e", port, mb, "--"], capture_output=True, cwd=root)
        _ports_seen[port] = r.returncode == 0
    return _ports_seen[port]

def is_comment(text):
    s = text.lstrip()
    return s.startswith(("#", "//", "*", "/*")) or s.startswith(('"""', "'''"))

for p in changed:
    if EXEMPT.search(p):
        continue
    if CODE.search(p):
        for n, text in added_lines(p):
            if is_comment(text):
                continue
            if MODEL.search(text) and "allow-model-literal:" not in text:
                findings.append(("model", p, n, "a model id or provider as a value in code (RULES/07-A) — resolve it from the hoard or env with no default", text.strip()))
            for m in PORT.finditer(text):
                # an EXISTING port (named anywhere in the base tree) stays, per RULES/07-C; only a new one is judged
                if int(m.group(1)) < 10000 and "allow-port:" not in text and not port_on_base(m.group(1)):
                    findings.append(("port", p, n, f"a new port {m.group(1)} — RULES/07-C asks a random five-digit port in 10000–32767, checked free", text.strip()))
    if p.endswith(".md"):
        lines = git("show", f"{head}:{p}").splitlines()
        if not lines:
            continue
        # A fenced block is code, never a heading: a fence closes only on the same mark at least as long, so a
        # ``` line inside a ```` fence (a note quoting a page) stays inside it (the fence-row fix note, 2026-12-12).
        fenced, mark = [], ""
        for l in lines:
            m = re.match(r"^\s{0,3}(`{3,}|~{3,})", l)
            if m:
                run = m.group(1)
                if not mark:
                    mark = run
                elif run[0] == mark[0] and len(run) >= len(mark):
                    mark = ""
                fenced.append(True)
                continue
            fenced.append(bool(mark))
        log_at = next((i for i, l in enumerate(lines)
                       if not fenced[i] and re.match(r"^##\s+CHANGE LOG\s*$", l)), None)
        new_lines = {n for n, _ in added_lines(p)}
        for i, l in enumerate(lines):
            if fenced[i] or not l.startswith("## "):
                continue
            why = None
            if log_at is not None and i > log_at:
                why = "a section after the CHANGE LOG (RULES/06) — fold it into the body; the log stays last"
            elif re.match(r"^##\s+(?:\d{4}-\d{2}-\d{2}\b|.*\b[Aa]ppended\b)", l):
                why = "an appended, dated section (RULES/06) — fold it into the body and say so in the CHANGE LOG"
            if why is None:
                continue
            # a section THIS branch added fails; one the file already carried is a note — RULES/06 asks it folded on
            # the next touch, and the judge decides whether this touch is the one (a push is not blocked by history)
            if (i + 1) in new_lines:
                findings.append(("fold", p, i + 1, why, l.strip()))
            else:
                notes.append(("fold-note", p, i + 1, why.replace("(RULES/06)", "(RULES/06, already in the file)"), l.strip()))

# the capability register: stale after a change to bin/ or a capability card (measured 15 s on the heart)
if at_head and any(p.startswith("bin/") or p.startswith(".agents/assets/agents/capabilities") for p in changed):
    r = subprocess.run(["bash", "bin/gates/capabilities.sh", "--check"], capture_output=True, text=True, cwd=root)
    if r.returncode != 0:
        findings.append(("register", ".agents/assets/agents/capabilities.md", 0,
                         "the capability register is stale — run `bash bin/gates/capabilities.sh` and commit it", ""))

def q(s):
    return s.replace('"', "'")[:160]

if notes:
    print(f"lessons-guard-notes[{len(notes)}]{{class,file,line,why,text}}:")
    for c, p, n, why, text in notes:
        print(f'  "{c}","{p}","{n}","{q(why)}","{q(text)}"')
if not findings:
    print(f'lessons-guard[1]{{state,files}}:\n  "clean","{len(changed)} changed file(s) judged against the merge base"')
    sys.exit(0)
print(f"lessons-guard[{len(findings)}]{{class,file,line,why,text}}:")
for c, p, n, why, text in findings:
    print(f'  "{c}","{p}","{n}","{q(why)}","{q(text)}"')
print("help: a waiver is written on the line (`allow-model-literal: <why>` · `allow-port: <why>`); the judge reads it", file=sys.stderr)
sys.exit(1)
PY
