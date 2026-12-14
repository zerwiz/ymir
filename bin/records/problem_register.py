#!/usr/bin/env python3
"""problem_register.py — the one writer of a project's problem register (plan 424).

The register is `$YMIR_HOME/hodd/reports/problems/<project>.md`: a short preamble, then one TOON block

    row[N]{id,found,where,what,evidence,owner,state,plan,guard}:
      "P-0001","2026-12-13","<where>","<what>","<evidence>","<owner>","open","424","none"

then a `## CHANGE LOG`. This module is called by bin/records/problem.sh, which wraps every write in the
home door (home-sync.sh begin / ship). It never runs git itself.

Laws it keeps:
  - a row with no evidence, no owner or no `what` is refused (a rumour is not a row)
  - an id is never reused: an id already in the file, anywhere in it, is refused
  - an existing row is never reordered or removed; `add` touches no existing line but the header
  - `move` edits only the named fields of its one row, in place, and records the change in the CHANGE LOG
  - state=guard is refused while guard is none
  - N in the header is the number of rows in the block, always

Exit: 0 written (or check clean) · 1 refused / check found faults · 2 usage.
"""
from __future__ import annotations

import argparse
import csv
import datetime as _dt
import fcntl
import io
import os
import re
import socket
import sys

FIELDS = ["id", "found", "where", "what", "evidence", "owner", "state", "plan", "guard"]
STATES = ["open", "doing", "fixed", "guard", "retired"]
HEADER = re.compile(r"^row\[(\d+)\]\{" + ",".join(FIELDS) + r"\}:\s*$")
ROWLINE = re.compile(r'^\s+"P-\d+"')
ID_RX = re.compile(r"^P-\d{4,}$")
EMPTY = {"", "none", "-", "n/a", "na", "?", "todo", "tbd", "unknown", "unowned", "nobody"}


def refuse(msg: str, code: int = 1) -> "NoReturn":  # type: ignore[name-defined]
    print(f"problem: refused — {msg}", file=sys.stderr)
    raise SystemExit(code)


def parse_row(line: str) -> list[str]:
    rdr = csv.reader(io.StringIO(line.strip()), escapechar="\\", doublequote=False, skipinitialspace=True)
    return next(rdr)


def fmt_row(vals: list[str]) -> str:
    out = []
    for v in vals:
        v = v.replace("\\", "\\\\").replace('"', '\\"')
        out.append(f'"{v}"')
    return "  " + ",".join(out)


class Register:
    def __init__(self, path: str):
        self.path = path
        with open(path, encoding="utf-8") as f:
            self.lines = f.read().split("\n")
        if self.lines and self.lines[-1] == "":
            self.lines.pop()
            self.trailing_nl = True
        else:
            self.trailing_nl = False
        self.header = next((i for i, l in enumerate(self.lines) if HEADER.match(l)), -1)
        if self.header < 0:
            refuse(f"{path} has no `row[N]{{{','.join(FIELDS)}}}:` header — not a register this door can keep")

    def block_end(self) -> int:
        """Index one past the last row of the block (rows are contiguous after the header)."""
        i = self.header + 1
        while i < len(self.lines) and ROWLINE.match(self.lines[i]):
            i += 1
        return i

    def all_rows(self) -> list[tuple[int, list[str]]]:
        rows = []
        for i, l in enumerate(self.lines):
            if ROWLINE.match(l):
                try:
                    rows.append((i, parse_row(l)))
                except Exception:
                    rows.append((i, []))
        return rows

    def set_n(self) -> None:
        n = self.block_end() - self.header - 1
        self.lines[self.header] = re.sub(r"^row\[\d+\]", f"row[{n}]", self.lines[self.header])

    def text(self) -> str:
        return "\n".join(self.lines) + ("\n" if self.trailing_nl else "")


def write_locked(path: str, mutate) -> str:
    """Read, mutate and rewrite the register under an exclusive lock on the file itself."""
    with open(path, "r+", encoding="utf-8") as fh:
        fcntl.flock(fh, fcntl.LOCK_EX)
        reg = Register(path)
        summary = mutate(reg)
        after = reg.text()
        fh.seek(0)
        fh.write(after)
        fh.truncate()
        fh.flush()
        os.fsync(fh.fileno())
        return summary


def seed(path: str, project: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    today = _dt.date.today().isoformat()
    with open(path, "x", encoding="utf-8") as f:
        f.write(
            f"# The problem register — project {project} (plan 424)\n\n"
            "Append-only (RULES/06). One row per fault: a claim with evidence, never prose. Written only through\n"
            "`bin/records/problem.sh`.\n\n"
            f"row[0]{{{','.join(FIELDS)}}}:\n\n"
            "## CHANGE LOG\n\n"
            f"- **{today}** — problem.sh: register opened for project {project}.\n"
        )


def blank(v: str | None) -> bool:
    return v is None or v.strip().lower() in EMPTY


def cmd_add(a) -> int:
    for name in ("what", "evidence", "owner"):
        if blank(getattr(a, name)):
            refuse(f"a row with no {name} is not filed (plan 424: {'a rumour' if name == 'evidence' else 'unfiled'})"
                   f" — give --{name}")
    for name in ("what", "evidence", "owner", "where", "plan", "guard"):
        v = getattr(a, name) or ""
        if "\n" in v or "\r" in v:
            refuse(f"--{name} holds a line break; a row is one line")
    state = a.state or "open"
    if state not in STATES:
        refuse(f"state {state!r} is not one of {' · '.join(STATES)}")
    guard = (a.guard or "none").strip() or "none"
    if state == "guard" and blank(guard):
        refuse("state=guard with guard=none — name the check that goes red if the fault returns (--guard)")
    if a.id and not ID_RX.match(a.id):
        refuse(f"id {a.id!r} is not P-<nnnn>")
    if not os.path.exists(a.file):
        seed(a.file, a.project)

    def mutate(reg: Register) -> str:
        used = {}
        for i, r in reg.all_rows():
            if r:
                used.setdefault(r[0], []).append(i + 1)
        if a.id:
            if a.id in used:
                refuse(f"id {a.id} is already used (line {', '.join(map(str, used[a.id]))}); ids are never reused")
            rid = a.id
        else:
            top = max((int(k[2:]) for k in used if ID_RX.match(k)), default=0)
            rid = f"P-{top + 1:04d}"
        found = a.found or _dt.date.today().isoformat()
        where = a.where or socket.gethostname().split(".")[0]
        vals = [rid, found, where, a.what.strip(), a.evidence.strip(), a.owner.strip(), state,
                (a.plan or "none").strip() or "none", guard]
        at = reg.block_end()
        reg.lines.insert(at, fmt_row(vals))
        reg.set_n()
        return rid

    rid = write_locked(a.file, mutate)
    print(f"problem: filed {rid} in {a.file}")
    return 0


def changelog_insert(reg: Register, entry: str) -> None:
    c = next((i for i, l in enumerate(reg.lines) if l.strip() == "## CHANGE LOG"), -1)
    if c < 0:
        reg.lines += ["", "## CHANGE LOG", "", entry]
        return
    last = c
    i = c + 1
    while i < len(reg.lines):
        l = reg.lines[i]
        if l.startswith("#"):
            break
        if l.startswith("- ") or (l.startswith("  ") and not ROWLINE.match(l) and last > c):
            last = i
        elif l.strip() and not l.startswith("  "):
            break
        elif ROWLINE.match(l):
            break
        i += 1
    if last == c:
        reg.lines.insert(c + 1, "")
        reg.lines.insert(c + 2, entry)
    else:
        reg.lines.insert(last + 1, entry)


def cmd_move(a) -> int:
    if blank(a.by):
        refuse("a move names who made it (--by <seat>)")
    if a.state and a.state not in STATES:
        refuse(f"state {a.state!r} is not one of {' · '.join(STATES)}")
    if not os.path.exists(a.file):
        refuse(f"no register at {a.file}")
    changes = {k: getattr(a, k) for k in ("state", "owner", "plan", "guard", "evidence") if getattr(a, k) is not None}
    if not changes:
        refuse("a move changes something: --state, --owner, --plan, --guard or --evidence")
    for k in ("owner", "evidence"):
        if k in changes and blank(changes[k]):
            refuse(f"a row's {k} cannot be moved to empty")

    def mutate(reg: Register) -> str:
        hits = [(i, r) for i, r in reg.all_rows() if r and r[0] == a.id]
        if not hits:
            refuse(f"no row {a.id} in {a.file}")
        if len(hits) > 1:
            refuse(f"id {a.id} is carried by {len(hits)} rows (lines {', '.join(str(i + 1) for i, _ in hits)}); "
                   "a move would be a guess — file the fault, do not pick one")
        i, r = hits[0]
        if len(r) != len(FIELDS):
            refuse(f"row {a.id} (line {i + 1}) has {len(r)} fields, not {len(FIELDS)}")
        row = dict(zip(FIELDS, r))
        old = dict(row)
        for k, v in changes.items():
            row[k] = v.strip()
        if row["state"] == "guard" and blank(row["guard"]):
            refuse(f"{a.id} cannot move to state=guard while guard is {row['guard'] or 'none'!s} — "
                   "name the check that goes red if it returns (--guard)")
        diff = [f"{k} {old[k]}→{row[k]}" for k in FIELDS if old[k] != row[k]]
        if not diff:
            refuse(f"{a.id} already reads that way; nothing to move")
        reg.lines[i] = fmt_row([row[k] for k in FIELDS])
        today = _dt.date.today().isoformat()
        why = f" Why: {a.why.strip()}." if a.why else ""
        changelog_insert(reg, f"- **{today}** — {a.by.strip()}, through problem.sh move: {a.id} "
                              f"{' · '.join(diff)}.{why}")
        return "; ".join(diff)

    summary = write_locked(a.file, mutate)
    print(f"problem: moved {a.id} — {summary}")
    return 0


def cmd_check(a) -> int:
    if not os.path.exists(a.file):
        print(f"problem: no register at {a.file}")
        return 1
    reg = Register(a.file)
    faults = []
    end = reg.block_end()
    n_head = int(HEADER.match(reg.lines[reg.header]).group(1))
    n_block = end - reg.header - 1
    if n_head != n_block:
        faults.append(f"header says row[{n_head}] but the block holds {n_block} row(s)")
    seen: dict[str, list[int]] = {}
    for i, r in reg.all_rows():
        if not (reg.header < i < end):
            faults.append(f"line {i + 1}: a row outside the block ({r[0] if r else '?'})")
        if len(r) != len(FIELDS):
            faults.append(f"line {i + 1}: {len(r)} fields, not {len(FIELDS)}")
            continue
        row = dict(zip(FIELDS, r))
        seen.setdefault(row["id"], []).append(i + 1)
        if blank(row["evidence"]):
            faults.append(f"line {i + 1}: {row['id']} has no evidence")
        if blank(row["owner"]):
            faults.append(f"line {i + 1}: {row['id']} has no owner")
        if row["state"] not in STATES:
            faults.append(f"line {i + 1}: {row['id']} state {row['state']!r} is not a state")
        if row["state"] == "guard" and blank(row["guard"]):
            faults.append(f"line {i + 1}: {row['id']} is state=guard with guard=none")
    for k, ls in seen.items():
        if len(ls) > 1:
            faults.append(f"id {k} is carried by {len(ls)} rows (lines {', '.join(map(str, ls))})")
    if faults:
        print(f"problem_check[{len(faults)}]{{fault}}:")
        for f in faults:
            print(f'  "{f}"')
        return 1
    print(f"problem: {a.file} is whole — {n_block} row(s), ids unique, N true")
    return 0


def main(argv: list[str]) -> int:
    p = argparse.ArgumentParser(prog="problem_register.py")
    sub = p.add_subparsers(dest="verb", required=True)
    ad = sub.add_parser("add")
    ad.add_argument("--file", required=True)
    ad.add_argument("--project", required=True)
    for k in ("id", "found", "where", "what", "evidence", "owner", "state", "plan", "guard"):
        ad.add_argument(f"--{k}")
    mv = sub.add_parser("move")
    mv.add_argument("--file", required=True)
    mv.add_argument("--project", required=True)
    mv.add_argument("id")
    for k in ("state", "owner", "plan", "guard", "evidence", "by", "why"):
        mv.add_argument(f"--{k}")
    ck = sub.add_parser("check")
    ck.add_argument("--file", required=True)
    ck.add_argument("--project", required=True)
    a = p.parse_args(argv)
    return {"add": cmd_add, "move": cmd_move, "check": cmd_check}[a.verb](a)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
