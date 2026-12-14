#!/usr/bin/env bash
# pending.sh — everything that is waiting on the operator, in ONE list.
#
#   bin/seat/pending.sh [--json]
#
# Near-the-loop only works if the operator can see, in one place, what is blocked on him.
# Today that knowledge is scattered across four truthful-but-separate shelves. This door
# reads them and prints one list; it never decides anything, and it never writes.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'pending.sh — everything that is waiting on the operator, in ONE list.'; exit 0 ;; esac; fi
set -u
JSON=0
[ "${1-}" = "--json" ] && JSON=1
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
ymir_home_root HOME_DIR 2>/dev/null || { printf "%s: the home is unresolved — call bin/vault/hoard-lib.sh\n" "$(basename "$0")" >&2; exit 2; }
hoard_state_dir STATE 2>/dev/null || STATE="$HOME_DIR/state"

python3 - "$ROOT" "$HOME_DIR" "$STATE" "$JSON" <<'PY'
import json, os, re, subprocess, sys, glob

root, home, state, as_json = sys.argv[1:5]
as_json = as_json == "1"
items = []

def add(kind, what, where, age="", **detail):
    # `detail` carries the fields a surface needs to ANSWER the item (a decision's id and recommendation, a wake's
    # line), so a window never parses them back out of `what` (plan 406 §3.8, Landviði's Decisions app).
    items.append({"kind": kind, "what": what, "where": where, "since": age, **detail})

# 1 · open pull requests — a merge is the operator's seal, so an open PR is waiting on him
try:
    out = subprocess.run(["gh", "pr", "list", "--repo", "zerwiz/ymir", "--state", "open",
                          "--json", "number,title,createdAt"],
                         capture_output=True, text=True, timeout=25).stdout
    for p in json.loads(out or "[]"):
        add("pull request", f'#{p["number"]} {p["title"][:70]}', "github", p.get("createdAt", "")[:10])
except Exception:
    pass

# 1b · open decisions, each with its recommendation (bin/agents/decision.sh, plan 388)
try:
    out = subprocess.run(["bash", os.path.join(root, "bin/agents/decision.sh"), "list", "--json", "--fleet"],
                         env={**os.environ, "DECISION_STATE": state},
                         capture_output=True, text=True, timeout=25).stdout
    for d in json.loads(out or "[]"):
        on = d.get("machine", "")
        add("decision", f'{d["id"]}@{on} {d["question"][:90]} → recommended: {d["recommend"][:60]}', "decision.sh show",
            d.get("at", "")[:10], id=d["id"], machine=on, question=d["question"], recommend=d.get("recommend", ""),
            why=d.get("why", ""), decision_kind=d.get("kind", ""))
except Exception:
    pass

# 1c · a worker's question nobody has answered (eindri-answer.sh moves it to answered/)
for p in sorted(glob.glob(os.path.join(state, "eindri-questions", "*.md"))):
    errand = os.path.basename(p)[:-3]
    with open(p, errors="ignore") as fh:
        first = next((l.strip().lstrip("# ") for l in fh if l.strip()), "")
    if first:
        import datetime
        add("question", f"{errand}: {first[:140]}", "eindri-answer.sh",
            datetime.date.fromtimestamp(os.path.getmtime(p)).isoformat(), errand=errand, question=first)

# 1d · the problem register (plan 424): one line per project file, never a row each
# columns end: …, owner, state, plan, guard
for p in sorted(glob.glob(os.path.join(home, "hodd/reports/problems/*.md"))):
    opened, ownerless = 0, 0
    with open(p, errors="ignore") as fh:
        for line in fh:
            cells = line.strip().rstrip(",").strip('"').split('","')
            if len(cells) >= 9 and cells[0].startswith("P-") and cells[-3] in ("open", "doing"):
                opened += 1
                ownerless += cells[-4] in ("", "none")
    if opened:
        add("problems", f"{os.path.basename(p)[:-3]}: {opened} open, {ownerless} with no owner",
            os.path.relpath(p, home))

# 2 · the wake queue — a line in it is a message the seat has not answered yet.
# The age is the LINE'S OWN when it carries one (many do: `at=2026-11-06T…`, or a
# run id `ask-20261106T204447Z`), never a guess from the file's mtime — every line
# shares one mtime and painting them all the same age would be an invention. The cut
# is 160 characters so a shelf and a path survive whole: at 90 the cards read
# "…/Documents/ymi", which names nothing a hand can open.
def age_of(line):
    m = re.search(r"(20\d{2}-\d{2}-\d{2})", line)
    if m:
        return m.group(1)
    m = re.search(r"\b(\d{4})(\d{2})(\d{2})T\d{6}Z", line)
    if m:
        return f"{m.group(1)}-{m.group(2)}-{m.group(3)}"
    # Next best truth: the line names a shelf ("report filed at /…/x.md"). That file's
    # own mtime is its real date, and the card already prints the path beside it.
    m = re.search(r"(/[^\s()]+)", line)
    if m:
        p = m.group(1).rstrip('.,;')
        try:
            if os.path.exists(p):
                import datetime
                return datetime.date.fromtimestamp(os.path.getmtime(p)).isoformat()
        except Exception:
            pass
    return ""

q = os.path.join(state, ".wake-queue")
if os.path.exists(q):
    for n, line in enumerate(open(q, errors="ignore"), 1):
        s = line.strip()
        if s:
            add("wake", s[:160], ".wake-queue", age_of(s), line=n, text=s[:2000])

# 3 · mail drafts — a drafted letter waits for a word before it leaves
try:
    out = subprocess.run(["bash", os.path.join(root, "systems/snotra/services/letters/mail-send.sh"), "status"],
                         capture_output=True, text=True, timeout=25).stdout
    for line in out.splitlines():
        if "draft" in line.lower() and ("r-" in line or "waiting" in line.lower()):
            add("mail draft", line.strip()[:160], "mail-send status")
except Exception:
    pass

# 3b · a PR raised for review but not judged — the loop asked, and no verdict has landed
# (plan 206). The marker pair is the truth: `raised-pr-<n>.<head>` exists, `pr-<n>.<head>` does not.
try:
    reviewed = os.path.join(state, ".reviewed")
    raised = glob.glob(os.path.join(reviewed, "raised-pr-*")) if os.path.isdir(reviewed) else []
    for rp in raised:
        tag = os.path.basename(rp)[len("raised-"):]          # pr-<n>.<head>
        if not os.path.exists(os.path.join(reviewed, tag)):
            n, _, head = tag.partition(".")
            add("review", f"PR #{n.replace('pr-', '')} at {head[:12]} — asked, not yet judged", "review-watch", "")
except Exception:
    pass

# 4 · the status shelf — lines the record itself marks as the operator's
for p in glob.glob(os.path.join(home, "hodd/docs/status/*.md")):
    for line in open(p, errors="ignore"):
        s2 = line.strip()
        # only a TOON row counts: it starts with a quote and carries cells
        if not s2.startswith('"'):
            continue
        cells = [c.strip(' "') for c in s2.rstrip(',').split('","')]
        if len(cells) < 4:
            continue
        state = cells[2].lower() if len(cells) > 2 else ""
        if "needs the operator" in state or "needs his word" in state:
            add("decision", f'{cells[1]} — {cells[0]}', os.path.relpath(p, home))

if as_json:
    print(json.dumps({"count": len(items), "items": items}))
else:
    print(f'pending[{len(items)}]{{kind,what,where,since}}:')
    for i in items:
        print(f'  "{i["kind"]}","{i["what"]}","{i["where"]}","{i["since"]}"')
    if not items:
        print('  "nothing","nothing is waiting on the operator","-","-"')
PY
