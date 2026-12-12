#!/usr/bin/env bash
# test_picture_judge_card.sh — the picture judge's card cannot overwrite the media it judges
# (pull request 1047; the judge's items on heads 9eb55e417 and 1aad367d5).
#
# WHY. Three rounds were spent on one fault class: a read-only figure whose `permission` block
# still let an unprompted command write or delete. `-n` guards output files, not ffmpeg's
# auxiliary writers — measured on ffmpeg 9.0.2, `ffmpeg -n -i clip.mp4 -progress clip.mp4 -f
# null -` emptied the clip (3459 bytes -> 0). This test holds:
#   1. the bash block allows only `ffmpeg -n …` unprompted, and every named-file option is denied
#      AFTER that allow, where OpenCode's last matching rule decides;
#   2. the verdicts, computed with OpenCode's own matcher (Wildcard: `*` -> `.*` under the `s`
#      flag, so a pattern crosses `/`), so a real command line is judged, not a rule list;
#   3. the Gate's wording: the card never claims an existing file is never overwritten;
#   4. the same block in every harness link (they are symlinks to this one card).
#
# Run: bash tests/test_picture_judge_card.sh   ·   exit 0 all pass, 1 a failure.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CARD="$ROOT/.agents/agents/picture-judge.md"
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }

[ -r "$CARD" ] || { printf 'FAIL the card is missing: %s\n' "$CARD"; exit 1; }

python3 - "$CARD" <<'PY'
import re, sys

card = open(sys.argv[1], encoding="utf-8").read()
fails = []
oks = []

def ok(m):  oks.append(m)
def bad(m): fails.append(m)

# ── the front matter, and its bash block in file order ────────────────────────────────────────
m = re.match(r"^---\n(.*?)\n---\n", card, re.S)
if not m:
    print("FAIL no front matter"); sys.exit(1)
try:
    import yaml
    front = yaml.safe_load(m.group(1))
except Exception as exc:                                    # no PyYAML: say so, do not guess
    print("FAIL cannot parse the front matter: %s" % exc); sys.exit(1)

bash = front.get("permission", {}).get("bash")
if not isinstance(bash, dict) or not bash:
    print("FAIL permission.bash is not a block"); sys.exit(1)
rules = [{"pattern": p, "action": a} for p, a in bash.items()]
ok("permission.bash parses from the card (%d rules, file order)" % len(rules))

edit = front.get("permission", {}).get("edit") or {}
ok("edit denies every path by default") if edit.get("*") == "deny" else bad("edit does not deny '*'")

# ── OpenCode's matcher, copied from its Wildcard module ───────────────────────────────────────
def match(s, pat):
    out = ""
    for ch in (pat or "").replace("\\", "/"):
        if ch in ".+^${}()|[]\\":
            out += "\\" + ch
        elif ch == "*":
            out += ".*"
        elif ch == "?":
            out += "."
        else:
            out += ch
    if out.endswith(" .*"):
        out = out[:-3] + "( .*)?"
    return re.fullmatch(out, (s or "").replace("\\", "/"), re.S) is not None

def verdict(cmd):
    hit = None
    for r in rules:                                         # findLast: the last match decides
        if match(cmd, r["pattern"]):
            hit = r
    return hit or {"action": "ask", "pattern": "(default)"}

# 1. the allow, and the denies in the right order
allow_at = next((i for i, r in enumerate(rules)
                 if r["pattern"] == "ffmpeg -n *" and r["action"] == "allow"), -1)
if allow_at >= 0:
    ok("`ffmpeg -n *` is allowed")
else:
    bad("`ffmpeg -n *` is not allowed")

WRITERS = ["-progress", "-vstats", "-passlogfile", "-dump_attachment", "-sdp_file",
           "-print_graphs_file", "-report"]
for opt in WRITERS:
    deny = [i for i, r in enumerate(rules)
            if r["action"] == "deny" and opt in r["pattern"] and r["pattern"].startswith("ffmpeg ")]
    if not deny:
        bad("no ffmpeg deny covers %s" % opt)
    elif not all(i > allow_at for i in deny):
        bad("the deny for %s comes before the allow, so the allow wins" % opt)
    else:
        ok("a deny after the allow covers %s" % opt)

# 2. real command lines, judged
DANGEROUS = [
    "ffmpeg -n -i clip.mp4 -progress clip.mp4 -f null -",
    "ffmpeg -n -i /media/ep/clip.mp4 -progress /media/ep/clip.mp4 -f null -",
    "ffmpeg -n -i clip2.mp4 -vstats_file clip2.mp4 -f null -",
    "ffmpeg -n -i /media/ep/clip.mp4 -vstats -f null -",
    "ffmpeg -n -i /media/ep/clip.mp4 -passlogfile /media/ep/clip.mp4 -f null -",
    "ffmpeg -n -i /media/ep/clip.mp4 -dump_attachment /media/ep/clip.mp4 -f null -",
    "ffmpeg -n -i /media/ep/clip.mp4 -sdp_file /media/ep/clip.mp4 -f null -",
    "ffmpeg -n -i clip4.mp4 -print_graphs_file clip4.mp4 -f null -",
    "ffmpeg -report -n -i /media/ep/clip.mp4 -f null -",
    "ffprobe -v error -o /media/ep/clip.mp4 /media/ep/clip.mp4",
    "cat /media/ep/judging.md > /media/ep/clip.mp4",
]
for cmd in DANGEROUS:
    v = verdict(cmd)
    ok("denied: %s" % cmd) if v["action"] == "deny" else bad(
        "%s is %s by %r" % (cmd, v["action"], v["pattern"]))

SAFE = [
    "ffmpeg -n -i /media/ep/clip.mp4 -f null -",
    "ffmpeg -n -i /media/ep/clip.mp4 -vf fps=1 /media/scratch/f_%03d.png",
    "ffprobe -v error -show_streams /media/ep/clip.mp4",
    "cat /media/ep/judging.md",
]
for cmd in SAFE:
    v = verdict(cmd)
    ok("allowed unprompted: %s" % cmd) if v["action"] == "allow" else bad(
        "%s is %s by %r" % (cmd, v["action"], v["pattern"]))

# a bare ffmpeg, or one without -n, must still ask
for cmd in ("ffmpeg -i /media/ep/clip.mp4 /media/out.mp4",
            "ffmpeg -y -i /media/ep/clip.mp4 /media/out.mp4"):
    v = verdict(cmd)
    ok("asks (no -n): %s" % cmd) if v["action"] == "ask" else bad(
        "%s is %s by %r" % (cmd, v["action"], v["pattern"]))

# 3. the Gate's wording
gate = re.search(r"^## Gates\n(.*?)^## ", card, re.S | re.M)
if not gate:
    bad("the card has no Gates section")
else:
    body = gate.group(1)
    bad("the Gate still claims an existing file is never overwritten") \
        if "an existing file is never overwritten" in body else \
        ok("the Gate no longer claims an existing file is never overwritten")
    ok("the Gate names the auxiliary writers it denies") \
        if "-progress" in body and "-print_graphs_file" in body else \
        bad("the Gate does not name the auxiliary writers")

print()
for line in oks:
    print("ok   " + line)
for line in fails:
    print("FAIL " + line)
print("\n%d passed, %d failed" % (len(oks), len(fails)))
sys.exit(1 if fails else 0)
PY
PYRC=$?
[ "$PYRC" -eq 0 ] && PASS=$((PASS + 1)) || FAIL=$((FAIL + 1))

# ── 4. every harness link is the same card ────────────────────────────────────────────────────
for h in .claude .codex .cursor .opencode .pi; do
  link="$ROOT/$h/agents/picture-judge.md"
  if [ ! -e "$link" ]; then
    bad "$h/agents/picture-judge.md is missing"
  elif [ ! -L "$link" ]; then
    bad "$h/agents/picture-judge.md is a copy, not the link to the one card"
  else
    ok "$h/agents/picture-judge.md links the canonical card"
  fi
done

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
