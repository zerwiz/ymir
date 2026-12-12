#!/usr/bin/env python3
"""check-rollup.py — one row per check name: the newest, which is the row GitHub shows.

WHY (2026-12-12). A pull request's checks answer to its HEAD SHA, and the same sha gets a SECOND
suite whenever the body is mended and the pull request is reopened — the gate workflow listens to
`pull_request` opened/synchronized/reopened, and an edit alone re-runs nothing. The old suite keeps
its red row in `statusCheckRollup` beside the new green one, so a reader that walks every row
refuses a head that is in fact green, and no body mend can ever remove the row.

Measured that day on #1101 and #1098: `whole-tree` was `completed/success` at one suite id and
`completed/failure` at an older one, for the same sha. The seal road refused both as red.

GitHub's own pull-request page shows the newest row per check. This is that rule, in one place, so
`pr-seal.sh watch` and its judge's road cannot disagree about which row is real.

TWO THINGS A ROW IS NOT. It is not "newest" by `completedAt`: a row that is still running carries
`completedAt: 0001-01-01T00:00:00Z`, so that key hides a pending check under an older green one and
the door would merge past a run it has not seen finish. `startedAt` is when the suite began, and the
later it began the newer it is, whatever it has finished to — but a QUEUED row has not begun either
(`startedAt: 0001-01-01`), so an unfinished row always outranks a finished one: the door waits for an
answer rather than merging past a check that has not run. And a row is not identified by its `name`
alone: two workflows may carry a same-named job, so the identity is (workflowName, name), or the
`context` of a StatusContext. A row's `id` is not in gh's rollup and is never used as a key.

  check-rollup.py latest [<file>]   # stdin or the file: a statusCheckRollup array; prints the newest per name
  check-rollup.py --selftest        # the rule, proved on the planted rows it names
  check-rollup.py --help
"""
import json
import sys

HELP = __doc__


def _key(c):
    """What a row IS: its workflow and name (a StatusContext has a context and no workflow)."""
    return (c.get("workflowName") or "", c.get("name") or c.get("context") or "?")


def _is_status(c):
    """A commit status (StatusContext) rather than a check run: it has a state and no status."""
    return c.get("__typename") == "StatusContext" or ("state" in c and "status" not in c)


def _unfinished(c):
    """Is this row still owed an answer? A CheckRun has a status; a StatusContext has a state."""
    if _is_status(c):
        return (c.get("state") or "").upper() in ("", "PENDING", "EXPECTED", "QUEUED")
    return (c.get("status") or "").upper() != "COMPLETED"


def _when(c):
    """How late this row is: unfinished rows first, then when it STARTED.

    Never `completedAt`: a running row's stamp is `0001-01-01`, which would let an older finished
    green hide a newer run that has not answered yet. And a QUEUED row has no `startedAt` either, so
    an unfinished row outranks every finished one — the door waits for an answer rather than merging
    past a check that has not run. An empty stamp (a StatusContext) sorts first among its kind.
    """
    if _is_status(c):
        # A StatusContext is an EVENT, not a run: `POST /statuses` writes `pending` and later the verdict, and
        # each carries its own stamp (gh's `startedAt` is the status's createdAt). The newest stamp IS the
        # verdict, so a runner's own earlier `pending` never hides its later `success` (bin/forge/local-ci.sh,
        # 2026-12-12). Without a stamp the order cannot be read, so an unstamped pending still outranks
        # everything, and an unstamped verdict ranks below every stamped row: the door waits, never guesses.
        when = c.get("startedAt") or ""
        if when and not when.startswith("0001-"):
            return (1, when, "")
        return (2 if _unfinished(c) else 0, "", "")
    return (1 if _unfinished(c) else 0, c.get("startedAt") or "", c.get("completedAt") or "")


def latest(roll):
    """The newest check row per (workflow, name), in the order those first appeared."""
    best = {}
    order = []
    for c in roll or []:
        k = _key(c)
        if k not in best:
            order.append(k)
            best[k] = c
        elif _when(c) > _when(best[k]):
            best[k] = c
    return [best[k] for k in order]


def _selftest():
    """The rule, proved on planted rows. The count is counted, never written by hand."""
    ran = []

    def check(cond, what):
        assert cond, what
        ran.append(what)

    def row(**kw):
        base = {"__typename": "CheckRun", "workflowName": "The gate", "name": "whole-tree",
                "status": "COMPLETED", "conclusion": "SUCCESS"}
        base.update(kw)
        return base

    old = row(conclusion="FAILURE", startedAt="2026-12-12T09:40:05Z", completedAt="2026-12-12T10:00:12Z")
    new = row(startedAt="2026-12-12T10:20:18Z", completedAt="2026-12-12T10:35:00Z")
    ctx = {"__typename": "StatusContext", "context": "gitleaks", "state": "SUCCESS"}

    got = latest([old, new, ctx])
    check([c.get("name") or c.get("context") for c in got] == ["whole-tree", "gitleaks"],
          "a status context beside a check survives")
    check(got[0]["conclusion"] == "SUCCESS", "the newest row wins")

    # a NEWER red is never hidden by an older green: the newest row is the verdict, whatever it says
    regress = row(conclusion="FAILURE", startedAt="2026-12-12T11:00:00Z",
                  completedAt="2026-12-12T11:10:00Z")
    check(latest([new, regress])[0]["conclusion"] == "FAILURE", "a newer red must not be hidden")

    # a RUNNING row is newer than a finished one it started after, even though gh stamps its
    # completedAt 0001-01-01 — the exact stamp that once hid a pending run under an older green
    running = row(status="IN_PROGRESS", conclusion="", startedAt="2026-12-12T11:30:00Z",
                  completedAt="0001-01-01T00:00:00Z")
    check(latest([new, running])[0]["status"] == "IN_PROGRESS",
          "a newer run must not hide under an older green")

    # a QUEUED row has not started either: both stamps are 0001-01-01, so a stamp-order key would
    # hide it under an older green and the door would merge past a check that never ran
    queued = row(status="QUEUED", conclusion="", startedAt="0001-01-01T00:00:00Z",
                 completedAt="0001-01-01T00:00:00Z")
    check(latest([new, queued])[0]["status"] == "QUEUED", "an unrun check must not hide under an older green")
    check(latest([queued, new])[0]["status"] == "QUEUED", "the order of the rows must not matter")

    # two workflows may carry the same job name: the identity is the pair, so neither hides the other
    other = row(workflowName="Ymir secret scan", name="whole-tree", conclusion="FAILURE",
                startedAt="2026-12-12T10:20:20Z")
    both = latest([new, other])
    check(len(both) == 2, "a same-named job in another workflow is another check")
    check(sorted(_key(c) for c in both) == [("The gate", "whole-tree"), ("Ymir secret scan", "whole-tree")],
          "the identity is the workflow and the name")

    # a commit status is an event: the runner's own pending, then its verdict — the newest stamp wins
    def sc(state, when=None):
        r = {"__typename": "StatusContext", "context": "local-ci", "state": state}
        if when:
            r["startedAt"] = when
        return r
    pend, done = sc("PENDING", "2026-12-12T09:00:00Z"), sc("SUCCESS", "2026-12-12T09:05:00Z")
    check(latest([pend, done])[0]["state"] == "SUCCESS", "a status's newer verdict wins over its older pending")
    check(latest([done, pend])[0]["state"] == "SUCCESS", "the order of the status rows must not matter")
    check(latest([done, sc("PENDING", "2026-12-12T09:10:00Z")])[0]["state"] == "PENDING",
          "a newer pending (a re-run) is not hidden by an older verdict")
    check(latest([done, sc("FAILURE", "2026-12-12T09:10:00Z")])[0]["state"] == "FAILURE",
          "a newer red status is never hidden by an older green")
    check(latest([done, sc("PENDING")])[0]["state"] == "PENDING",
          "an unstamped pending outranks a stamped verdict: the door waits")

    # an empty rollup is an empty list, never an error
    check(latest([]) == [] and latest(None) == [], "an empty rollup is an empty list")
    print("check-rollup --selftest: %d ok" % len(ran))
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
