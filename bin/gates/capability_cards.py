#!/usr/bin/env python3
"""capability_cards.py — the capability cards, read from the scripts themselves (the engine of `capabilities.sh`).

A card is a comment block inside the script it describes, so the two cannot be separated:

    # card:
    #   id: fleet-tell
    #   does: send one line to any agent on any machine
    #   when: tell the other machine; message an agent; steer a worker
    #   run: bin/fleet/fleet-tell.sh --to <target> -- "<text>"
    #   effect: write, network
    #   test: bin/fleet/tests/test_fleet_tell.sh
    # end card

The registry is BUILT on every read and never stored, so it cannot drift. Roots: the tracked tree, plus every
directory named (one per line) in the home's `config/card-roots`, which is how a private shelf carries cards in
the same format. Every door reads this one registry: `capabilities.sh find`, the MCP tool, the pre-write look.

  find "<words>" [--limit N] [--json]   search by intent; the `when` lines count most
  cards [--json]                        every card
  check                                 refuse a card that is malformed or names a file that is not there
  audit                                 report only: doors with no card, cards with no test, overlapping `when`,
                                        cards nobody looked up in 30 days
  before-write <path> [--purpose TEXT]  for a NEW script: the closest cards, so it is not written twice
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(os.environ.get("YMIR_CARDS_ROOT") or Path(__file__).resolve().parents[2])
SCHEMA = Path(__file__).resolve().parents[2] / "config" / "capability.schema.json"
SCAN = 250  # a card sits in the head of its file
SUFFIXES = (".sh", ".py", ".mjs", ".ts")
STOP = set("the and for with that this from into are was not all any use when new its one our how can a an of to in on is it".split())
STALE_DAYS = 30


def schema() -> dict:
    return json.loads(SCHEMA.read_text(encoding="utf-8"))


def home() -> Path:
    # the one resolver (src/ymir_runtime/paths.py): YMIR_HOME, then the recorded choice, then the one default
    import sys as _sys
    from pathlib import Path as _Path
    _src = str(_Path(__file__).resolve().parents[2] / "src")
    if _src not in _sys.path:
        _sys.path.insert(0, _src)
    from ymir_runtime.paths import ymir_home as _ymir_home
    return Path(_ymir_home(os.environ))


def state_dir() -> Path:
    return Path(os.environ.get("YMIR_STATE_DIR") or home() / "state")


def parse(text: str) -> list[tuple[dict, list[str]]]:
    """Every card block in the head of a file, as (fields, problems)."""
    out, cur, problems = [], None, []
    for line in text.splitlines()[:SCAN]:
        s = line.rstrip()  # a card starts at column 0: an indented example in a docstring is not one
        if s == "# card:":
            if cur is not None:
                out.append((cur, problems + ["the block has no '# end card'"]))
            cur, problems = {}, []
            continue
        if cur is None:
            continue
        if s == "# end card":
            out.append((cur, problems))
            cur = None
            continue
        m = re.match(r"^#\s+([a-z_]+):\s*(.*)$", s)
        if not m:
            problems.append(f"a line that is not 'key: value': {s[:60]!r}")
            if not s.startswith("#"):
                out.append((cur, problems + ["the block has no '# end card'"]))
                cur = None
            continue
        if m.group(1) in cur:
            problems.append(f"'{m.group(1)}' is written twice")
        cur[m.group(1)] = m.group(2).strip()
    if cur is not None:
        out.append((cur, problems + ["the block has no '# end card'"]))
    return out


def items(value: str, sep: str) -> list[str]:
    return [x.strip() for x in (value or "").split(sep) if x.strip()]


def tracked(root: Path) -> list[Path]:
    r = subprocess.run(["git", "-c", "safe.directory=*", "-C", str(root), "ls-files", "-z"], capture_output=True)
    if r.returncode == 0:
        names = [os.fsdecode(n) for n in r.stdout.split(b"\0") if n]
    else:  # not a checkout (a shelf in a plain folder)
        names = [str(p.relative_to(root)) for p in root.rglob("*") if p.is_file()]
    return [root / n for n in sorted(names)
            if n.endswith(SUFFIXES) and "node_modules/" not in n and "/tests/" not in f"/{n}"]


def extra_roots() -> list[Path]:
    f = home() / "config" / "card-roots"
    if not f.is_file():
        return []
    out = []
    for line in f.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            p = Path(os.path.expandvars(os.path.expanduser(line)))
            out.append(p if p.is_absolute() else home() / p)
    return out


def registry() -> list[dict]:
    """Every card of every root: its fields, where it lives, and what is wrong with it."""
    sch = schema()
    known, required = set(sch["properties"]), sch["required"]
    effects = set(sch["effects"])
    rows = []
    for shelf, root in [("tree", ROOT)] + [("home", r) for r in extra_roots()]:
        if not root.is_dir():
            rows.append({"id": "", "shelf": shelf, "file": str(root), "problems": ["a card root that is not a folder"]})
            continue
        for path in tracked(root):
            try:
                text = path.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            if "# card:" not in text:
                continue
            for fields, problems in parse(text):
                problems = list(problems)
                problems += [f"'{k}' is missing" for k in required if not fields.get(k)]
                problems += [f"'{k}' is not a card field" for k in fields if k not in known]
                cid = fields.get("id", "")
                if cid and not re.fullmatch(sch["properties"]["id"]["pattern"], cid):
                    problems.append(f"id '{cid}' is not lower-case words joined by dashes")
                problems += [f"effect '{e}' is not one of {', '.join(sorted(effects))}"
                             for e in items(fields.get("effect", ""), ",") if e not in effects]
                test = fields.get("test", "")
                if test and not (root / test).is_file():
                    problems.append(f"test '{test}' is not a file")
                for tok in fields.get("run", "").split():
                    if re.fullmatch(r"[\w.-]+(/[\w.-]+)+\.(sh|py|mjs|ts)", tok) and not (root / tok).is_file():
                        problems.append(f"run names '{tok}', which is not a file")
                rows.append({**{k: fields.get(k, "") for k in known}, "shelf": shelf, "root": str(root),
                             "file": str(path.relative_to(root)), "problems": problems})
    seen: dict[str, str] = {}
    for r in rows:
        if r["id"] and r["id"] in seen:
            r["problems"].append(f"id '{r['id']}' is already carried by {seen[r['id']]}")
        seen.setdefault(r["id"], r["file"])
    return rows


def words(text: str) -> set[str]:
    out = set()
    for w in re.findall(r"[a-z0-9]+", (text or "").lower()):
        if len(w) > 1 and w not in STOP:
            out.add(w[:-1] if len(w) > 3 and w.endswith("s") and not w.endswith("ss") else w)
    return out


def score(card: dict, query: str) -> int:
    q = words(query)
    if not q:
        return 0
    total, phrase = 0, " ".join(query.lower().split())
    for w in items(card.get("when", ""), ";"):
        if w.lower() in phrase or phrase in w.lower():
            total += 10
        hit = q & words(w)
        total = total + 3 * len(hit)
    total += 4 * len(q & words(card.get("id", "").replace("-", " ")))
    total += 2 * len(q & words(card.get("name", "")))
    total += len(q & words(card.get("does", "")))
    return total


def find(query: str, limit: int = 5, rows: list[dict] | None = None) -> list[dict]:
    rows = registry() if rows is None else rows
    scored = [(score(r, query), r) for r in rows if r.get("id")]
    return [{**r, "score": s} for s, r in sorted(scored, key=lambda x: (-x[0], x[1]["id"])) if s > 0][:limit]


def count(door: str, query: str, ids: list[str]) -> None:
    """One line per look through a door. A count that cannot be written never stops the look."""
    try:
        d = state_dir()
        d.mkdir(parents=True, exist_ok=True)
        with open(d / "capability-usage.jsonl", "a", encoding="utf-8") as fh:
            fh.write(json.dumps({"at": int(time.time()), "door": door, "query": query[:200], "ids": ids}) + "\n")
    except OSError:
        pass


def used_since(days: int) -> tuple[set[str], bool]:
    path, cut = state_dir() / "capability-usage.jsonl", time.time() - days * 86400
    seen: set[str] = set()
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError:
        return seen, False
    old_enough = False
    for line in lines:
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if row.get("at", 0) < cut:
            old_enough = True
        else:
            seen.update(row.get("ids", []))
    return seen, old_enough


def q(value: object) -> str:
    return '"' + " ".join(str(value).split()).replace('"', "'") + '"'


def table(name: str, cols: list[str], rows: list[list[object]]) -> None:
    print(f"{name}[{len(rows)}]{{{','.join(cols)}}}:")
    for row in rows:
        print("  " + ",".join(q(v) for v in row))


def cmd_find(args: list[str]) -> int:
    limit, as_json, door, text, i = 5, False, "cli", [], 0
    while i < len(args):
        if args[i] == "--limit" and i + 1 < len(args):
            limit, i = int(args[i + 1]), i + 2
        elif args[i] == "--door" and i + 1 < len(args):
            door, i = args[i + 1], i + 2
        elif args[i] == "--json":
            as_json, i = True, i + 1
        else:
            text.append(args[i])
            i += 1
    query = " ".join(text).strip()
    if not query:
        print('usage: capabilities.sh find "<what you are about to do>" [--limit N] [--json]', file=sys.stderr)
        return 2
    hits = find(query, limit)
    count(door, query, [h["id"] for h in hits])
    if as_json:
        print(json.dumps(hits))
    elif hits:
        table("capabilities", ["id", "does", "run", "effect", "file"],
              [[h["id"], h["does"], h["run"], h["effect"], h["file"] if h["shelf"] == "tree"
                else f"{h['root']}/{h['file']}"] for h in hits])
    else:
        print(f"no card matches {query!r} — not every door carries a card yet: also look in bin/INDEX.md and bin/<folder>/INDEX.md")
    return 0 if hits else 1


def cmd_cards(args: list[str]) -> int:
    rows = [r for r in registry() if r.get("id")]
    if "--json" in args:
        print(json.dumps(rows))
    else:
        table("cards", ["id", "does", "run", "shelf"], [[r["id"], r["does"], r["run"], r["shelf"]] for r in rows])
    return 0


def cmd_check(_: list[str]) -> int:
    rows = registry()
    bad = [(r["file"], r.get("id", ""), p) for r in rows for p in r["problems"] if r["shelf"] == "tree"]
    # a private shelf is reported, never a reason to refuse a public change
    for r in rows:
        for p in r["problems"] if r["shelf"] != "tree" else []:
            print(f"warning: {r['file']}: {p}", file=sys.stderr)
    if bad:
        table("card_findings", ["file", "id", "problem"], [list(b) for b in bad])
        return 1
    print(f"capability cards: {len([r for r in rows if r['shelf'] == 'tree'])} card(s) in the tree, all well formed")
    return 0


def cmd_audit(_: list[str]) -> int:
    rows = [r for r in registry() if r.get("id")]
    carded = {r["file"] for r in rows if r["shelf"] == "tree"}
    doors = [p for p in tracked(ROOT)
             if p.relative_to(ROOT).as_posix().startswith("bin/") and p.suffix == ".sh"
             and "/checks.d/" not in p.as_posix() and not p.name.endswith("-lib.sh")]
    bare = [p.relative_to(ROOT).as_posix() for p in doors if p.relative_to(ROOT).as_posix() not in carded]
    findings = [["no test", r["id"], r["file"]] for r in rows if not r["test"]]
    owner: dict[str, str] = {}
    for r in rows:
        for w in items(r["when"], ";"):
            key = " ".join(sorted(words(w)))
            if key and owner.get(key, r["id"]) != r["id"]:
                findings.append(["two cards claim the same words", f"{owner[key]} + {r['id']}", w])
            owner.setdefault(key, r["id"])
    seen, old_enough = used_since(STALE_DAYS)
    if old_enough:  # silence means nothing until the count is older than the window
        findings += [[f"not looked up in {STALE_DAYS} days", r["id"], r["file"]] for r in rows if r["id"] not in seen]
    print(f"audit[1]{{doors,with_card,drafts,findings}}:\n  {len(doors)},{len(doors) - len(bare)},{len(bare)},{len(findings)}")
    if findings:
        table("card_audit", ["finding", "card", "where"], findings)
    folders: dict[str, int] = {}
    for b in bare:
        parts = b.split("/")
        folders[parts[1] if len(parts) > 2 else "root"] = folders.get(parts[1] if len(parts) > 2 else "root", 0) + 1
    table("drafts_by_folder", ["folder", "doors_without_a_card"], [[k, v] for k, v in sorted(folders.items(), key=lambda x: -x[1])])
    return 0  # report only: nothing is refused or deleted on this word


def is_new_script(path: Path) -> bool:
    posix = path.as_posix()
    if path.exists() or path.suffix not in SUFFIXES or "/tests/" in posix or "/checks.d/" in posix:
        return False
    return bool(re.search(r"(^|/)(bin|tools|scripts)/", posix))


def before_write(path: str, purpose: str = "", door: str = "before-write") -> str:
    """The note a writer reads before a new script lands; empty when this is not a new script."""
    p = Path(path)
    if not is_new_script(p):
        return ""
    carded = parse(purpose)
    query = " ".join([p.stem.replace("-", " ").replace("_", " ")]
                     + ([carded[0][0].get("does", ""), carded[0][0].get("when", "")] if carded else [])
                     + ([] if carded else [" ".join(l.lstrip("# ") for l in purpose.splitlines()[1:6] if l.startswith("#"))]))
    hits = find(query, 3)
    count(door, query, [h["id"] for h in hits])
    lines = [f"Find before you forge: {p.name} is a new script."]
    if hits:
        lines.append("The closest capabilities that already exist:")
        lines += [f"- {h['id']}: {h['does']} — {h['run']}" for h in hits]
        lines.append("Use one, or extend one. If the new script is still needed, say why in its card (`reason:`).")
    else:
        lines.append("No card is close to it. Check bin/<folder>/INDEX.md too.")
    if not carded:
        lines.append("A new script carries its card in the same change (config/capability.schema.json).")
    return "\n".join(lines)


def cmd_before_write(args: list[str]) -> int:
    if args[:1] == ["--claude-hook"]:  # the tool call arrives as JSON on stdin; the note goes back as context
        try:
            call = json.loads(sys.stdin.read() or "{}").get("tool_input") or {}
            note = before_write(str(call.get("file_path") or ""), str(call.get("content") or ""), "claude-hook")
        except Exception as exc:  # a look never blocks a write
            print(f"find-before-forge: could not look ({exc})", file=sys.stderr)
            return 0
        if note:
            print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": note}}))
        return 0
    if not args:
        print('usage: capabilities.sh before-write <path> [--purpose "<text>"]', file=sys.stderr)
        return 2
    purpose = args[args.index("--purpose") + 1] if "--purpose" in args[:-1] else ""
    note = before_write(args[0], "#!\n# " + purpose if purpose else "")
    print(note or f"{args[0]}: not a new script — nothing to look up")
    return 0


def main(argv: list[str]) -> int:
    verbs = {"find": cmd_find, "cards": cmd_cards, "check": cmd_check, "audit": cmd_audit, "before-write": cmd_before_write}
    if argv and argv[0] in verbs:
        return verbs[argv[0]](argv[1:])
    print(__doc__)
    return 0 if argv[:1] in (["-h"], ["--help"]) else 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
