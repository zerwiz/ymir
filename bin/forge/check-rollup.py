#!/usr/bin/env python3
"""check-rollup.py — one row per check name: the newest, which is the row GitHub shows.

WHY (2026-12-12). A pull request's checks answer to its HEAD SHA, and the same sha gets a SECOND
suite whenever the body is mended and the pull request is reopened — the gate workflow listens to
`pull_request` opened/synchronized/reopened, and an edit alone re-runs nothing. The old suite keeps
its red row in `statusCheckRollup` beside the new green one, so a reader that walks every row
refuses a head that is in fact green, and no body mend can ever remove the row.

Measured that day on #1101 and #1098: `whole-tree` was `completed/success` at one suite id and
`completed/failure` at an older one, for the same sha. The seal road refused both as red.

GitHub's own pull-request page shows the newest row per name. This is that rule, in one place, so
`pr-seal.sh watch` and its judge's road cannot disagree about which row is real.

  check-rollup.py latest [<file>]   # stdin or the file: a statusCheckRollup array; prints the newest per name
  check-rollup.py --selftest        # the rule, proved on four planted rows
  check-rollup.py --help
"""
import json
import sys

HELP = __doc__


def _when(c):
    """How late this row is. An empty stamp sorts first, so a StatusContext stays put."""
    return (c.get("completedAt") or "", c.get("startedAt") or "", c.get("id") or 0)


def latest(roll):
    """The newest check row per name, in the order the names first appeared."""
    best = {}
    order = []
    for c in roll or []:
        name = c.get("name") or c.get("context") or "?"
        if name not in best:
            order.append(name)
            best[name] = c
        elif _when(c) > _when(best[name]):
            best[name] = c
    return [best[n] for n in order]


def _selftest():
    def run(name):
        return {"__typename": "CheckRun", "name": name}

    old = dict(run("whole-tree"), status="COMPLETED", conclusion="FAILURE",
               startedAt="2026-12-12T09:40:05Z", completedAt="2026-12-12T10:00:12Z", id=1)
    new = dict(run("whole-tree"), status="COMPLETED", conclusion="SUCCESS",
               startedAt="2026-12-12T10:20:18Z", completedAt="2026-12-12T10:35:00Z", id=2)
    ctx = {"__typename": "StatusContext", "context": "gitleaks", "state": "SUCCESS"}

    got = latest([old, new, ctx])
    assert [c.get("name") or c.get("context") for c in got] == ["whole-tree", "gitleaks"], got
    assert got[0]["conclusion"] == "SUCCESS", "the newest row must win"

    # a NEWER red is never hidden by an older green: the newest row is the verdict, whatever it says
    regress = dict(old, startedAt="2026-12-12T11:00:00Z", completedAt="2026-12-12T11:10:00Z", id=9)
    assert latest([new, regress])[0]["conclusion"] == "FAILURE", "a newer red must not be hidden"

    # two different names both survive, and an empty rollup is an empty list, never an error
    assert len(latest([new, ctx])) == 2
    assert latest([]) == [] and latest(None) == []

    # a tie on stamps is broken by the row id, which GitHub issues in order: deterministic, so
    # two passes over the same rollup always judge the same row
    twin = dict(new, id=3)
    assert latest([new, twin])[0]["id"] == 3 and latest([twin, new])[0]["id"] == 3
    print("check-rollup --selftest: 5 ok")
    return 0


def main(argv):
    if not argv or argv[0] in ("-h", "--help"):
        print(HELP)
        return 0 if argv else 2
    if argv[0] == "--selftest":
        return _selftest()
    if argv[0] == "latest":
        if len(argv) > 1:
            with open(argv[1], encoding="utf-8") as fh:
                roll = json.load(fh)
        else:
            roll = json.load(sys.stdin)
        json.dump(latest(roll), sys.stdout)
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
