#!/usr/bin/env python3
"""report_struct.py — a worker's final report as fields, not as a first line to guess at (plan 395 item 11).

Sýn and the arm used to read the first `where:` line of a report file. The terminal act now ends every done or
unproven report with one fenced JSON block, built from what the act itself measured, and this door reads it.

    report_struct.py append <report-file> <status> [<line>]   add the block (once) to a report the act wrote
    report_struct.py read <report-file>                       print the fields as JSON; a report with no block is
                                                              read the old way and marked "legacy": true
    report_struct.py check <json-file>                        validate one object against the schema below

THE SCHEMA (config/report.schema.json is the same, for readers outside Python):
    version   1
    status    done | unproven | failed | needs-decision
    where     pushed | parked | local only | none      where the commit is
    pr        the pull request URL named in the line, or ""
    tests     how many evidence commands passed and failed: {"passed": n, "failed": n}
    evidence  [{"command": text, "exit": n}]            each claim's proof, as the act ran it
Nothing here runs a command: the fields come from the report the act already wrote.
"""
# card:
#   id: report-struct
#   does: give a worker's final report as JSON fields (status, where, pr, tests, evidence) and read them back
#   when: read a worker report; structured worker report; where is the commit; did the tests pass
#   run: python3 bin/agents/report_struct.py read <report-file>
#   effect: read, write
#   test: bin/agents/tests/test_report_struct.sh
#   reason: eindri-acclaim writes the report as prose; this is the same facts as fields, so a reader stops guessing at the first where: line
# end card
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("report_struct.py — a worker's final report as JSON fields (status, where, pr, tests, evidence). Usage: report_struct.py read <report-file>")
    raise SystemExit(0)
import json
import re
import sys

VERSION = 1
STATUSES = ("done", "unproven", "failed", "needs-decision")
WHERES = ("pushed", "parked", "local only", "none")
FIELDS = ("version", "status", "where", "pr", "tests", "evidence")
OPEN = "```json report"
BLOCK = re.compile(r"```json report\n(.*?)\n```", re.S)
PR = re.compile(r"https://github\.com/[^\s)>\]]+/pull/\d+")
EVIDENCE = re.compile(r"^\d+\. `(.*)` — exit (\d+)$", re.M)


def fields(text: str, status: str, line: str = "") -> dict:
    record = text.split("## Record", 1)[1] if "## Record" in text else ""
    where = re.search(r"^where: (pushed|parked|local only)\s*$", record, re.M)
    evidence = [{"command": m.group(1), "exit": int(m.group(2))} for m in EVIDENCE.finditer(text)]
    pr = PR.search(line) or PR.search(text)
    return {"version": VERSION, "status": status, "where": where.group(1) if where else "none",
            "pr": pr.group(0) if pr else "",
            "tests": {"passed": sum(e["exit"] == 0 for e in evidence), "failed": sum(e["exit"] != 0 for e in evidence)},
            "evidence": evidence}


def _count(v: object) -> bool:
    """An integer the schema accepts: JSON true/false is not one (bool is an int in Python)."""
    return isinstance(v, int) and not isinstance(v, bool)


def problems(doc: object) -> list[str]:
    """Every way doc fails config/report.schema.json; the two must agree (test_report_struct.sh holds them)."""
    if not isinstance(doc, dict):
        return ["a report is an object"]
    out = []
    extra = sorted(set(doc) - set(FIELDS))
    if extra:
        out.append("unknown field(s): " + ", ".join(extra))
    missing = [k for k in FIELDS if k not in doc]
    if missing:
        out.append("missing field(s): " + ", ".join(missing))
    if not (_count(doc.get("version")) and doc.get("version") == VERSION):
        out.append(f"version must be {VERSION}")
    if doc.get("status") not in STATUSES:
        out.append("status must be one of " + ", ".join(STATUSES))
    if doc.get("where") not in WHERES:
        out.append("where must be one of " + ", ".join(WHERES))
    if not isinstance(doc.get("pr"), str):
        out.append("pr is a string, empty when there is none")
    tests = doc.get("tests")
    if not (isinstance(tests, dict) and set(tests) == {"passed", "failed"}
            and all(_count(tests[k]) and tests[k] >= 0 for k in ("passed", "failed"))):
        out.append("tests is exactly {passed, failed}, counts of 0 or more")
    ev = doc.get("evidence")
    if not (isinstance(ev, list) and all(isinstance(e, dict) and set(e) == {"command", "exit"}
                                         and isinstance(e["command"], str) and _count(e["exit"]) for e in ev)):
        out.append("evidence is a list of exactly {command, exit}")
    return out


def legacy(text: str) -> dict:
    """A report written before the block: the first `where:` line, as Sýn used to read it."""
    where = re.search(r"^where: (.+)$", text, re.M)
    return {"version": 0, "legacy": True, "where": where.group(1).strip() if where else "none",
            "pr": (PR.search(text) or [""])[0] if PR.search(text) else ""}


def main(argv: list[str]) -> int:
    if len(argv) >= 3 and argv[0] == "append":
        path, status, line = argv[1], argv[2], argv[3] if len(argv) > 3 else ""
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        if BLOCK.search(text):
            return 0
        doc = fields(text, status, line)
        bad = problems(doc)
        if bad:
            print("report_struct: " + "; ".join(bad), file=sys.stderr)
            return 1
        with open(path, "a", encoding="utf-8") as fh:
            fh.write(f"\n## Result\n\n{OPEN}\n{json.dumps(doc, indent=1)}\n```\n")
        return 0
    if len(argv) == 2 and argv[0] == "read":
        try:
            with open(argv[1], encoding="utf-8") as fh:
                text = fh.read()
        except OSError as exc:
            print(f"report_struct: {exc}", file=sys.stderr)
            return 1
        found = BLOCK.search(text)
        try:
            doc = json.loads(found.group(1)) if found else legacy(text)
        except ValueError:
            print("report_struct: the result block is not JSON", file=sys.stderr)
            return 1
        print(json.dumps(doc))
        return 0
    if len(argv) == 2 and argv[0] == "check":
        try:
            with open(argv[1], encoding="utf-8") as fh:
                bad = problems(json.load(fh))
        except (OSError, ValueError) as exc:
            print(f"report_struct: {exc}", file=sys.stderr)
            return 1
        for item in bad:
            print(item)
        return 1 if bad else 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
