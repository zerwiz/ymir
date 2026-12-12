#!/usr/bin/env python3
# card:
#   id: skill-rank
#   does: rank skills and capability cards for skill-find.sh
#   when: change how skill-find ranks its answers
#   run: bin/agents/skill-find.sh "<words>"
#   effect: read
#   test: .agents/tests/skill-find-words.test.sh
#   reason: the ranking half of skill-find, in Python because bash cannot score words
# end card
"""skill_rank.py — the ranking half of `skill-find.sh` (not a door of its own).

WHY (plan 416, measured 2026-12-12): the finder matched the whole query as ONE literal phrase, so
"batch pr", "gather branches" or "wake queue" found nothing although the doors existed, and an agent
that finds nothing improvises.

It reads the skill rows on stdin (`label TAB name TAB path TAB description`, one per skill) and adds
the capability cards of `bin/**` (the registry `capabilities.sh find` and `ymir_capability` read).
Every word of the query must be in a hit, in any order; hits are ranked by where the words sit (name,
then a card's `when` lines, then the description). Then the bodies are searched. When nothing carries
every word, the three closest doors are printed: the answer is never "nothing".
"""
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print('skill_rank.py — card: id: skill-rank does: rank skills and capability cards for skill-find.sh when: change how skill-find ranks its answers run: bin/agents/ski…')
    raise SystemExit(0)
import os
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve()
sys.path.insert(0, str(HERE.parents[1] / "gates"))

FILLER = set("a an the to of in on is it do does i we you my our how what which can for with and".split())
LIMIT = 8


def stem(word: str) -> str:
    """A light stem, so "prs", "branches" and "testing" meet "pr", "branch" and "test"."""
    if len(word) > 5 and word.endswith("ing"):
        return word[:-3]
    if len(word) > 4 and word.endswith(("ches", "shes", "sses", "xes")):
        return word[:-2]
    if len(word) > 2 and word.endswith("s") and not word.endswith("ss"):
        return word[:-1]
    return word


def split(text: str) -> list[str]:
    return re.findall(r"[a-z0-9]+", (text or "").lower())


def carries(word: str, tokens: list[str]) -> bool:
    """A short word ("pr") must be a whole word; a longer one may start a word ("test" in "testing")."""
    if len(word) < 4:
        return any(stem(t) == word for t in tokens)
    return any(t.startswith(word) or stem(t) == word for t in tokens)


def cards(root: Path) -> list[dict]:
    os.environ.setdefault("YMIR_CARDS_ROOT", str(root))
    try:
        import capability_cards  # noqa: PLC0415
        rows = [r for r in capability_cards.registry() if r.get("id")]
    except Exception as exc:  # noqa: BLE001 — the skills are still searched, and the gap is said
        print(f"skill-find: the capability cards could not be read ({exc}) — skills only", file=sys.stderr)
        return []
    out = []
    for r in rows:
        base = "" if r["shelf"] == "tree" else f"{r['root']}/"
        out.append({"kind": "door", "label": "door", "name": r["id"], "path": base + r["file"],
                    "name_text": r["id"], "when": r.get("when", ""),
                    "desc": r.get("does", ""), "run": r.get("run", "")})
    return out


def skills(stream) -> list[dict]:
    out = []
    for line in stream:
        parts = line.rstrip("\n").split("\t", 3)
        if len(parts) != 4 or not parts[1]:
            continue
        label, name, path, desc = parts
        out.append({"kind": "skill", "label": label, "name": name, "path": path,
                    "name_text": name, "when": "", "desc": desc, "run": ""})
    return out


def score(item: dict, words: list[str], phrase: str) -> tuple[int, int]:
    """(how many query words are in it, how strongly)."""
    name, when, desc = split(item["name_text"]), split(item["when"]), split(item["desc"] + " " + item["run"])
    squashed = "".join(name)  # "model testing" is the skill `modeltesting`
    found, points = 0, 0
    for w in words:
        in_name = carries(w, name) or (len(w) > 3 and w in squashed)
        in_when, in_desc = carries(w, when), carries(w, desc)
        if in_name or in_when or in_desc:
            found += 1
            points += 6 * in_name + 3 * in_when + 1 * in_desc
    stems = [stem(t) for t in split(phrase)]
    if len(stems) > 1:
        for clause in item["when"].split(";"):
            have = [stem(t) for t in split(clause)]
            if any(have[i:i + len(stems)] == stems for i in range(len(have))):
                points += 20
                break
        if "".join(split(phrase)) == squashed or stem("".join(split(phrase))) == stem(squashed):
            points += 30
    return found, points


def show(item: dict, note: str = "") -> None:
    bold, dim, off = ("\033[1m", "\033[2m", "\033[0m")
    print(f"{bold}[{item['label']} · {item['name']}]{off} {item['path']}{f' {dim}{note}{off}' if note else ''}")
    desc = item["desc"] if len(item["desc"]) <= 220 else item["desc"][:219] + "…"
    print(f"        {dim}{desc}{off}")
    if item["run"]:
        print(f"        run: {item['run']}")


def body_has(item: dict, words: list[str], root: Path) -> bool:
    path = Path(item["path"]) if os.path.isabs(item["path"]) else root / item["path"]
    try:
        tokens = list(set(split(path.read_text(encoding="utf-8", errors="replace"))))
    except OSError:
        return False
    return all(carries(w, tokens) for w in words)


def main(argv: list[str]) -> int:
    root = Path(argv[0])
    phrase = " ".join(argv[1:]).strip()
    words = [stem(w) for w in split(phrase) if w not in FILLER] or [stem(w) for w in split(phrase)]
    first: dict[str, dict] = {}
    for item in skills(sys.stdin):  # rows arrive in shelf order: an earlier shelf wins a name
        first.setdefault(item["name"], item)
    items = list(first.values()) + cards(root)
    ranked = sorted(((score(i, words, phrase), i) for i in items),
                    key=lambda x: (-x[0][0], -x[0][1], x[1]["kind"] != "door", x[1]["name"]))
    full = [i for (found, _), i in ranked if words and found == len(words)]
    note, hits = "", full
    if not hits and words:
        hits = [i for i in items if i["kind"] == "skill" and body_has(i, words, root)]
        note = "(in the body)"
    if hits:
        for item in hits[:LIMIT]:
            show(item, note)
        more = f" ({len(hits) - LIMIT} weaker ones not shown)" if len(hits) > LIMIT else ""
        print(f"\n{min(len(hits), LIMIT)} match(es){more}. Read the one you need; do not read them all.")
        return 0
    print(f'no skill or door carries every word of "{phrase}" — the three closest:')
    for _, item in ranked[:3]:
        show(item, "(closest)")
    print("\nIf none of these is the job, report the gap; do not improvise.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
