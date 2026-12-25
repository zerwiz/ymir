#!/usr/bin/env python3
"""veil.py — the Veil's ledger and its roads (bin/agents/veil.sh is the door; read its header)."""
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("veil.py — the Veil's ledger and its roads (bin/agents/veil.sh is the door; read its header).")
    raise SystemExit(0)
import fcntl
import json
import os
import re
import secrets
import socket
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "forge"))
import forge_road

STATE = Path(os.environ["VEIL_STATE"])
LEDGER = STATE / "ledger.jsonl"
RECEIPT_S = int(os.environ.get("VEIL_RECEIPT_S", "120") or 120)
RED_S = int(os.environ.get("VEIL_RED_S", "600") or 600)
GIVE_UP_S = int(os.environ.get("VEIL_GIVE_UP_S", "86400") or 86400)
PANE_TRIES = int(os.environ.get("VEIL_PANE_TRIES", "3") or 3)
STALE_S = int(os.environ.get("VEIL_STALE_S", "172800") or 172800)  # older than this is history: never resent
SETTLE = os.environ.get("VEIL_SETTLE", "on") != "off"
SETTLE_EVERY_S = int(os.environ.get("VEIL_SETTLE_EVERY_S", "600") or 600)
TELL = os.environ.get("VEIL_TELL_DOOR", "")
PANE = os.environ.get("VEIL_PANE_DOOR", "")
REPLY = os.environ.get("VEIL_REPLY_DOOR", "")
HERMES = os.environ.get("VEIL_HERMES_CLI", "hermes")
# the alarm table's door for a writer that wakes the arm itself (plan 430): a reminder is a digest line, not a wake
WAKE_GATE = os.environ.get("VEIL_WAKE_GATE", str(Path(__file__).resolve().parent.parent / "notify" / "wake_gate.py"))
ANSWERS = {"received": "RECEIVED", "accepted": "ACCEPTED", "rework": "REWORK"}
# what a road says when the one it was to reach no longer exists: trying again cannot change the answer
GONE = re.compile(r"no herdr pane is named or numbered|no agent answers to")
# the errand reports live beside the ledger's own dir (<state>/veil → <state>/eindri-reports)
REPORT_STATE = Path(os.environ.get("VEIL_REPORT_STATE", "") or STATE.parent)
try:
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "forge"))
    import landing_owed as LANDING  # noqa: E402  (plan 410 A1: the receipt's landing duty)
except Exception:  # a tree without the door still receipts; the duty is named missing by owed
    LANDING = None


def die(msg: str, code: int = 2) -> None:
    print(f"veil: {msg}", file=sys.stderr)
    sys.exit(code)


def q(v) -> str:
    return '"' + str(v).replace('"', "'") + '"'


def flat(text: str) -> str:
    return " ".join(str(text).split())


def append(event: dict) -> None:
    STATE.mkdir(parents=True, exist_ok=True)
    event.setdefault("ts", int(time.time()))
    with open(LEDGER, "a", encoding="utf-8") as fh:
        fcntl.flock(fh, fcntl.LOCK_EX)
        fh.write(json.dumps(event, ensure_ascii=False) + "\n")
        fh.flush()
        fcntl.flock(fh, fcntl.LOCK_UN)


def items() -> dict[str, dict]:
    out: dict[str, dict] = {}
    if not LEDGER.exists():
        return out
    for raw in LEDGER.read_text(encoding="utf-8", errors="replace").splitlines():
        try:
            ev = json.loads(raw)
        except ValueError:
            continue
        iid, kind = ev.get("id"), ev.get("event")
        if not iid:
            continue
        it = out.setdefault(iid, {"id": iid, "events": []})
        it["events"].append(kind)
        if kind == "sent":
            it.update({k: ev.get(k, "") for k in ("from", "kind", "text", "reply_to", "host")})
            it["sent"] = ev.get("ts", 0)
        elif kind in ANSWERS:
            it[kind] = ev.get("ts", 0)
            it[kind + "_by"] = ev.get("by", "")
            it[kind + "_note"] = ev.get("note", "")
        elif kind == "owed":
            it["owed"] = ev.get("ts", 0)
            it.update({"owed_" + k: ev.get(k, "") for k in ("errand", "branch", "repo", "why", "action")})
        elif kind == "landed":
            it["landed"] = ev.get("ts", 0)
            it["landed_pr"] = ev.get("pr", "")
        elif kind == "undeliverable":
            it["undeliverable"] = ev.get("ts", 0)
            it["undeliverable_why"] = ev.get("why", "")
        elif kind == "settled":
            it["settled"] = ev.get("ts", 0)
            it["settled_why"] = ev.get("why", "")
            it["settled_pr"] = ev.get("pr", "")
        elif kind in ("delivered", "resent", "alarmed", "undelivered"):
            it[kind] = ev.get("ts", 0)
            if kind == "undelivered":
                it["undelivered_why"] = ev.get("why", "")
            if kind == "undelivered" and ev.get("road") == "pane":
                it["pane_tries"] = it.get("pane_tries", 0) + 1
            it[kind + "_road"] = ev.get("road", "")
    return out


def stage(it: dict) -> str:
    # A RECEIPT IS NOT LANDED (plan 410 A1): a receipted report whose work is on one disk stays open until a PR exists
    if it.get("owed") and not it.get("landed"):
        return "OWED: PUSH"
    for k in ("accepted", "rework", "received"):
        if it.get(k):
            return ANSWERS[k]
    # SETTLED is not a receipt: nobody said "I have it". The sweep closed it because the pull request the report is
    # about was already merged or closed, so no work stands behind it; the reason is in the ledger.
    if it.get("settled"):
        return "SETTLED"
    # no road could carry it and none will: it ends here, with its reason, and is not sent again
    if it.get("undeliverable"):
        return "UNDELIVERABLE"
    return "UNRECEIVED"


def run(argv: list[str], timeout: int = 60) -> tuple[int, str]:
    try:
        done = subprocess.run(argv, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
        return done.returncode, ((done.stdout or "") + (done.stderr or "")).strip()
    except Exception as exc:  # a road that cannot answer has not carried anything
        return 127, str(exc)


def line_for(it: dict) -> str:
    return (f"[veil {it['id']}] {it.get('kind', 'report')} from {it.get('from', '?')}: {flat(it.get('text', ''))}"
            f" — answer: bin/agents/veil.sh received {it['id']} (then accepted|rework {it['id']})")


def to_target(target: str, frm: str, msg: str) -> tuple[bool, str]:
    """Hand one line to a named agent (bin/agents/tell.sh). A Hermes session whose gateway is not
    listening is reached through its own command line instead (`hermes --resume <id> -z`)."""
    rc, out = (127, "no reply door")
    if REPLY:
        rc, out = run([REPLY, "--from", frm, target, msg], 180)
    if rc == 0:
        return True, "tell"
    if target.startswith("hermes:") and target != "hermes:desktop":
        sid = target.split(":", 1)[1]
        rc2, out2 = run([HERMES, "--resume", sid, "-z", f"[from {frm}] {msg}"], 600)
        if rc2 == 0:
            return True, "hermes-cli"
        out = out + " | hermes-cli: " + out2[-120:]
    return False, out[-200:]


def to_pane(it: dict, why: str) -> tuple[bool, str]:
    if not PANE or not os.access(PANE, os.X_OK):
        return False, "no pane door"
    rc, out = run([PANE, "--from", f"veil {it['id']}", "--", line_for(it) + f" ({why})"], 90)
    # the pane door has said "the chat injection did not happen" with exit 0 (measured 2026-11-22):
    # a resend counts only when it LANDED, never because a door returned
    landed = rc == 0 and not re.search(r"did not (happen|accept)|could not inject|not injected", out)
    return landed, (out.splitlines() or [""])[-1][:160]


def cmd_send(args: list[str]) -> int:
    frm, kind, reply_to, queued, iid, text = os.environ.get("YMIR_MSG_FROM", "script veil"), "report", "", False, "", []
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("--from", "--kind", "--reply-to", "--id") and i + 1 < len(args):
            v = args[i + 1]
            if a == "--from":
                frm = v
            elif a == "--kind":
                if v not in ("report", "finding", "steer"):
                    die(f"--kind takes report, finding or steer, not '{v}'")
                kind = v
            elif a == "--reply-to":
                reply_to = v
            else:
                iid = v
            i += 2
            continue
        if a == "--queued":
            queued = True
            i += 1
            continue
        if a.startswith("--"):
            die(f"unknown flag {a}")
        text.append(a)
        i += 1
    body = flat(" ".join(text))
    if not body:
        die('send needs a message: veil.sh send --from "agent x" "what was built, and its proof"')
    iid = iid or f"veil-{int(time.time())}-{secrets.token_hex(2)}"
    if iid in items():
        die(f"the id {iid} is already in the ledger", 2)
    it = {"id": iid, "event": "sent", "from": flat(frm), "kind": kind, "text": body, "reply_to": reply_to,
          "host": socket.gethostname().split(".")[0]}
    append(dict(it))
    road, ok = "queued-by-caller", True
    if not queued:
        rc, out = run([TELL, "tell", "--from", flat(frm), "--class", "report", line_for(it)], 60)
        if rc == 0:
            road = "arm"
        else:
            ok, why = to_pane(it, "the arm refused: " + (out.splitlines() or ["no answer"])[-1][:80])
            road = "pane" if ok else "none"
    append({"id": iid, "event": "delivered" if ok else "undelivered", "road": road})
    print("veil-send[1]{id,kind,road,delivered,answer_with}:")
    print(f"  {q(iid)},{q(kind)},{q(road)},{q('yes' if ok else 'no')},{q('bin/agents/veil.sh received ' + iid)}")
    if not ok:
        print(f"veil: {iid} reached neither the arm nor the holder's pane — the sweep tries again", file=sys.stderr)
        return 1
    return 0


def cmd_answer(event: str, args: list[str]) -> int:
    if not args:
        die(f"{event} needs an id")
    iid, by, note = args[0], os.environ.get("YMIR_MSG_FROM", "") or os.environ.get("YMIR_SEAT_NAME", "the arm holder"), []
    i = 1
    while i < len(args):
        if args[i] == "--by" and i + 1 < len(args):
            by = args[i + 1]
            i += 2
            continue
        note.append(args[i])
        i += 1
    if event == "rework" and not note:
        die("rework needs its why: veil.sh rework <id> \"the test it lacks\"")
    it = items().get(iid)
    if not it or not it.get("sent"):
        die(f"no item {iid} in the ledger ({LEDGER})", 3)
    if event != "received" and not it.get("received"):
        append({"id": iid, "event": "received", "by": flat(by), "note": "(implied by " + event + ")"})
    append({"id": iid, "event": event, "by": flat(by), "note": flat(" ".join(note))})
    back = "-"
    if it.get("reply_to") and it.get("kind") != "steer":
        msg = f"{ANSWERS[event]} {iid}" + (f" — {flat(' '.join(note))}" if note else "")
        sent_ok, road = to_target(it["reply_to"], f"the arm holder ({flat(by)})", msg)
        back = f"told ({road})" if sent_ok else "not-told"
        append({"id": iid, "event": "answered-sender", "road": it["reply_to"], "ok": sent_ok, "why": road})
    print("veil-answer[1]{id,answer,by,sender}:")
    print(f"  {q(iid)},{q(ANSWERS[event])},{q(flat(by))},{q(back)}")
    if event in ("received", "accepted"):
        row = keep_duty(it)
        if row:
            print(f"veil: OWED: PUSH — {row['errand']} ({row.get('branch') or 'no branch named'}): {row['why']}. "
                  f"The receipt does not close it: it stays open until a pull request exists. Land it: {row['action']}")
    return 0


def keep_duty(it: dict) -> dict | None:
    """Record the landing duty of a report, once; None when nothing is owed or it is already recorded."""
    if it.get("owed"):
        return None
    row = owed_row(it)
    if row:
        append({"id": it["id"], "event": "owed", **{k: row.get(k, "") for k in ("errand", "branch", "repo", "why", "action")}})
    return row


def cmd_drained(args: list[str]) -> int:
    """`drained <id>…`: the arm holder's drain acknowledged wakes carrying these ids (plan 410). The wake reached the
    helm's turn, so each is RECEIVED, never ACCEPTED. The landing duty is written BEFORE the receipt, so a run cut
    short leaves the item unreceived and re-sent, never receipted with its duty lost. No pane is typed into."""
    done = 0
    for iid in dict.fromkeys(args):
        it = items().get(iid)
        if not it or not it.get("sent") or stage(it) not in ("UNRECEIVED", "UNDELIVERABLE"):
            continue
        keep_duty(it)
        append({"id": iid, "event": "received", "by": "the arm holder",
                "note": "drained: the wake reached the helm's turn"})
        done += 1
    print(f"veil-drained[1]{{received}}:\n  {done}")
    return 0


def undeliverable(it: dict, why: str) -> None:
    keep_duty(it)    # work on one disk stays owed, whatever became of the message about it
    append({"id": it["id"], "event": "undeliverable", "why": flat(why)[:300]})


def owed_row(it: dict, check: bool = True) -> dict | None:
    """The landing duty of a receipt (plan 410 A1): the report of `agent <errand>` names work no PR carries yet."""
    frm = it.get("from", "")
    if not frm.startswith("agent "):
        return None
    errand = frm.split(" ", 1)[1].strip()
    if not errand or not LANDING:
        return None
    try:
        return LANDING.owed_for(REPORT_STATE, errand, check=check, hint=it.get("text", ""))
    except Exception as exc:  # the duty is a record, never a reason the receipt fails
        print(f"veil: the landing duty of {it['id']} was not read: {exc}", file=sys.stderr)
        return None


def owed_items() -> list[dict]:
    return sorted((it for it in items().values() if it.get("owed") and not it.get("landed")), key=lambda it: it["owed"])


def cmd_owed(args: list[str]) -> int:
    """Every receipted report whose work is not landed, oldest first. --check asks GitHub again and closes each one a
    pull request now carries (a `landed` event); --read-only asks but writes nothing (the digest's road)."""
    check = "--check" in args or "--read-only" in args
    write = "--check" in args
    now = int(time.time())
    rows = []
    for it in owed_items():
        if check:
            again = owed_row(it, check=True)
            if again is None:
                if write:
                    append({"id": it["id"], "event": "landed", "pr": "found by owed --check"})
                continue
        rows.append(it)
    if "--json" in args:
        print(json.dumps({"now": now, "items": [{"id": it["id"], "errand": it.get("owed_errand", ""),
                                                  "branch": it.get("owed_branch", ""), "why": it.get("owed_why", ""),
                                                  "action": it.get("owed_action", ""), "age_s": now - int(it["owed"])}
                                                 for it in rows]}))
        return 0
    print(f"veil-owed[{len(rows)}]{{id,errand,branch,age_s,why,action}}:")
    for it in rows:
        print(f"  {q(it['id'])},{q(it.get('owed_errand', ''))},{q(it.get('owed_branch', '') or '-')},"
              f"{now - int(it['owed'])},{q(it.get('owed_why', ''))},{q(it.get('owed_action', ''))}")
    return 3 if rows else 0


def cmd_landed(args: list[str]) -> int:
    """Close an owed item by hand, naming the pull request that carries it. GitHub must say OPEN or MERGED."""
    if len(args) < 2 or not PR_URL.match(args[1]):
        die("landed needs an id and the pull request: veil.sh landed <id> <pull request URL>")
    it = items().get(args[0])
    if not it or not it.get("owed"):
        die(f"{args[0]} is not owed", 3)
    st = LANDING.pr_state(args[1]) if LANDING else None
    if st not in ("OPEN", "MERGED"):
        die(f"{args[1]} is {st or 'unread'} — only an OPEN or MERGED pull request lands work", 1)
    append({"id": args[0], "event": "landed", "pr": args[1]})
    print(f"veil: {args[0]} landed in {args[1]} ({st})")
    return 0


def cmd_steer(args: list[str]) -> int:
    """The arm holder steers an agent (a pane, an errand, a Hermes session): the line carries an id the
    agent answers with `veil.sh received <id>`, so the holder knows the steer landed."""
    frm, to, text, i = os.environ.get("YMIR_MSG_FROM", "the arm holder"), "", [], 0
    while i < len(args):
        if args[i] in ("--to", "--from") and i + 1 < len(args):
            if args[i] == "--to":
                to = args[i + 1]
            else:
                frm = args[i + 1]
            i += 2
            continue
        text.append(args[i])
        i += 1
    body = flat(" ".join(text))
    if not to or not body:
        die('steer needs --to <agent> and a line: veil.sh steer --to hermes:<session> "do this"')
    iid = f"veil-{int(time.time())}-{secrets.token_hex(2)}"
    append({"id": iid, "event": "sent", "from": flat(frm), "kind": "steer", "text": body, "reply_to": to,
            "host": socket.gethostname().split(".")[0]})
    msg = (f"[veil {iid}] steer: {body} — say you have it: run `bin/agents/veil.sh received {iid}` "
           f"(from the Ymir runtime), and report back with `bin/agents/veil.sh send`")
    ok, road = to_target(to, flat(frm), msg)
    append({"id": iid, "event": "delivered" if ok else "undelivered", "road": to + ":" + road})
    if not ok and GONE.search(road):
        undeliverable(items()[iid], road)
    print("veil-steer[1]{id,to,road,delivered}:")
    print(f"  {q(iid)},{q(to)},{q(road[:80])},{q('yes' if ok else 'no')}")
    return 0 if ok else 1


def row(it: dict, now: int) -> str:
    return (f"  {q(it['id'])},{q(stage(it))},{q(it.get('kind', ''))},{q(it.get('from', ''))},"
            f"{now - int(it.get('sent', now))},{q('yes' if it.get('resent') else 'no')},{q(it.get('text', '')[:120])}")


def cmd_status(args: list[str]) -> int:
    if not args:
        die("status needs an id")
    it = items().get(args[0])
    if not it or not it.get("sent"):
        die(f"no item {args[0]}", 3)
    print("veil-status[1]{id,stage,kind,from,age_s,resent,text}:")
    print(row(it, int(time.time())))
    if stage(it) == "UNDELIVERABLE":
        print(f"veil: undeliverable — {it.get('undeliverable_why', '')}")
    return 0


def cmd_wait(args: list[str]) -> int:
    if not args:
        die("wait needs an id")
    limit = RECEIPT_S
    if "--timeout" in args:
        limit = int(args[args.index("--timeout") + 1])
    end = time.time() + limit
    while True:
        it = items().get(args[0])
        if not it:
            die(f"no item {args[0]}", 3)
        if stage(it) == "UNDELIVERABLE":
            print(f"veil: {args[0]} undeliverable — {it.get('undeliverable_why', '')}", file=sys.stderr)
            return 4
        if stage(it) != "UNRECEIVED":
            print(f"veil: {args[0]} {stage(it)} by {it.get('received_by', '?')}")
            return 0
        if time.time() >= end:
            print(f"veil: {args[0]} not received within {limit}s — the sweep resends it to the holder's pane", file=sys.stderr)
            return 4
        time.sleep(2)


def unreceived(now: int) -> list[dict]:
    rows = [it for it in items().values() if it.get("sent") and stage(it) == "UNRECEIVED" and it.get("kind") != "steer"]
    return sorted(rows, key=lambda it: it["sent"])


def cmd_pending(args: list[str]) -> int:
    now = int(time.time())
    rows = unreceived(now)
    if "--json" in args:
        print(json.dumps({"now": now, "red_s": RED_S, "receipt_s": RECEIPT_S,
                          "items": [{"id": it["id"], "from": it.get("from"), "kind": it.get("kind"),
                                     "age_s": now - it["sent"], "resent": bool(it.get("resent"))} for it in rows]}))
        return 0
    print(f"veil-pending[{len(rows)}]{{id,stage,kind,from,age_s,resent,text}}:")
    for it in rows:
        print(row(it, now))
    return 0


PR_URL = re.compile(r"https?://[\w.:-]+/[\w.-]+/[\w.-]+/pulls?/\d+")
PR_ERRAND = re.compile(r"^agent pr-([\w.]+(?:-[\w.]+)*?)--([\w.-]+)-(\d+)-[a-z]+$")


def asked_state(value) -> tuple[int, str, dict]:
    """(when GitHub was last asked, what it said, the landing duties already decided) for one PR:
    `{"ts": …, "st": …, "owed": {"agent <errand>": owes}}`. A bare int, or a dict written before the owed
    decision was kept, is an older cache: it still throttles, and the duty is decided once more when the window
    has run out."""
    if isinstance(value, dict):
        try:
            ts = int(value.get("ts", 0) or 0)
        except (TypeError, ValueError):
            ts = 0
        owed = value.get("owed")
        return ts, str(value.get("st") or ""), (owed if isinstance(owed, dict) else {})
    try:
        return int(value or 0), "", {}
    except (TypeError, ValueError):
        return 0, "", {}


def prs_of(it: dict) -> list[str]:
    """The pull requests a report is about: every PR URL in its text, and the PR a review errand is named for
    (`agent pr-<owner>--<repo>-<n>-review`). A bare `PR #n` names no repository and is never guessed."""
    found = PR_URL.findall(it.get("text", ""))
    m = PR_ERRAND.match(it.get("from", ""))
    if m:
        host = forge_road.host_of_slug(f"{m.group(1)}/{m.group(2)}") if forge_road.forges() else "github.com"
        pull = "pull" if host == "github.com" else "pulls"
        found.append(f"https://{host}/{m.group(1)}/{m.group(2)}/{pull}/{m.group(3)}")
    return list(dict.fromkeys(found))


def settled_by(it: dict, now: int, asked: dict, seen: dict | None = None) -> tuple[str, str] | None:
    """(pr, why) when every pull request the report names is settled. MERGED settles: the work landed. CLOSED does
    not settle on its own (2026-12-13, judge of #1138): a closed, unmerged PR lands nothing, so it settles only when
    no landing duty stands behind the report (owed_row is None: a scout/review errand, or a branch another
    OPEN/MERGED PR carries); otherwise the report stays owed and keeps its receipt. An OPEN or unread PR is live work
    the holder still owes a receipt.

    ONE GITHUB QUESTION PER PR PER VEIL_SETTLE_EVERY_S, AND ONE LANDING DECISION PER REPORT (2026-12-13, the judge's
    second finding on #1138). A CLOSED, unlanded report stays UNRECEIVED by design, so asking owed_row again on every
    sweep — and owed_row asks `gh pr view` per URL and `gh pr list` per branch — turned the sweep into a GitHub
    hammer on a cron beat. The answer is kept beside the state (`owed`: sender -> owes), and inside the window the
    sweep reads it instead of asking. `seen` (url -> cache entry) carries this sweep's answers between reports."""
    prs = prs_of(it)
    if not prs or not LANDING:
        return None
    seen = seen if seen is not None else {}
    frm = it.get("from", "")
    states, closed = [], False
    for url in prs:
        ent = seen.get(url)
        if not isinstance(ent, dict):
            ts, cached, duties = asked_state(asked.get(url))
            if ts and now - ts < SETTLE_EVERY_S:
                ent = {"ts": ts, "st": cached, "owed": duties}   # already answered inside the window
            else:
                ent = {"ts": now, "st": LANDING.pr_state(url) or "", "owed": {}}
            asked[url] = ent
            seen[url] = ent
        st = str(ent.get("st") or "")
        if st not in ("MERGED", "CLOSED"):
            return None
        closed = closed or st == "CLOSED"
        states.append(f"{url} is {st}")
    why = "; ".join(states)
    if not closed:
        return prs[0], "settled by the sweep: " + why + " — no live work stands behind this report"
    # a closed, unmerged PR lands nothing: settle only when no landing duty stands behind THIS report
    duties = [seen[url].setdefault("owed", {}) for url in prs]
    if all(frm in d for d in duties):
        owes = any(bool(d[frm]) for d in duties)
    else:
        owes = owed_row(it, check=True) is not None
        for d in duties:
            d[frm] = owes
    if owes:
        # DATA-LOSS (2026-12-13): a CLOSED, unmerged PR used to settle here, and the report never reached
        # cmd_answer, where owed_row writes the landing duty. Closed work that no PR carries stays UNRECEIVED.
        return None
    return prs[0], ("settled by the sweep: " + why + " — the closed PR lands no work, and no landing duty "
                    "stands behind this report")


def finished(it: dict, seen: dict) -> bool:
    """Every PR the report names is merged or closed, as this sweep's `settled_by` just read it."""
    prs = prs_of(it)
    return bool(prs) and all(str((seen.get(u) or {}).get("st")) in ("MERGED", "CLOSED") for u in prs)


def asked_cache() -> tuple[Path, dict]:
    p = STATE / "settle-asked.json"
    try:
        return p, json.loads(p.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return p, {}


def to_arm(it: dict, why: str) -> tuple[bool, str]:
    """The arm's own queue (bin/voice/rodd-arm.sh tell): the road every holder drains, a pi arm included."""
    if not TELL or not os.access(TELL, os.X_OK):
        return False, "no arm door"
    # PLAN 430: a receipt REMINDER (the first send already woke the arm) is asked of the alarm table, which files it
    # in the morning digest unless the home's table says page. A refused or missing gate wakes as it always did.
    if os.path.isfile(WAKE_GATE):
        grc, gout = run([sys.executable, WAKE_GATE, "veil-receipt", f"veil-receipt:{it['id']}", line_for(it) + f" ({why})"], 20)
        if grc == 10:
            return True, "digest: " + (gout.splitlines() or [""])[-1][:100]
    rc, out = run([TELL, "tell", "--from", it.get("from") or "script veil", "--class", "report",
                   line_for(it) + f" ({why})"], 60)
    return rc == 0, (out.splitlines() or [""])[-1][:160]


def cmd_sweep(args: list[str]) -> int:
    dry = "--dry-run" in args
    now = int(time.time())
    resent, red, settled, quiet = 0, 0, 0, 0
    cache_path, asked = asked_cache()
    seen: dict[str, str] = {}
    for it in unreceived(now):
        age = now - it["sent"]
        if age >= RECEIPT_S and SETTLE:
            done = settled_by(it, now, asked, seen)
            if done:
                settled += 1
                if not dry:
                    append({"id": it["id"], "event": "settled", "pr": done[0], "why": done[1]})
                continue
        # AN OLD REPORT OR A FINISHED PR IS NOT WAKED AGAIN (2026-12-14): the first sweep after days off the clock
        # re-delivered dozens of them. Nothing is dropped: they stay in `pending` until the holder answers.
        if age >= STALE_S or (age >= RECEIPT_S and SETTLE and finished(it, seen)):
            quiet += 1
            continue
        # at least once: a pane resend that did not land is tried again on the next sweep, three times at most.
        # THE PANE IS NOT THE ONLY ROAD (2026-12-13): a pi arm has no pane the lock names, so on the heart every
        # pane resend failed ("no live pane for the lock owner", 45 of 45) and the id never reached the holder.
        # A resend the pane did not take goes into the arm's own queue, which every holder drains.
        if age >= RECEIPT_S and not it.get("resent") and it.get("pane_tries", 0) < PANE_TRIES:
            if dry:
                resent += 1
            else:
                why_line = f"no RECEIVED in {age}s — resent"
                ok, why = to_pane(it, why_line)
                append({"id": it["id"], "event": "resent" if ok else "undelivered", "road": "pane", "why": why})
                if not ok:
                    ok, why = to_arm(it, why_line)
                    if ok:
                        append({"id": it["id"], "event": "resent", "road": "arm", "why": why})
                resent += ok
        elif age >= RECEIPT_S and not it.get("resent") and not dry:
            # the pane tries are spent. The arm's queue is still asked each sweep; when it refuses too and the item
            # is VEIL_GIVE_UP_S old, it ends as undeliverable instead of ringing red for ever (P-0072)
            ok, why = to_arm(it, f"no RECEIVED in {age}s — resent")
            if ok:
                append({"id": it["id"], "event": "resent", "road": "arm", "why": why})
                resent += 1
            elif age >= GIVE_UP_S:
                undeliverable(it, f"pane: {it.get('undelivered_why', '')} · arm: {why}")
                continue
        if age >= RED_S:
            red += 1
            if not it.get("alarmed") and not dry:
                append({"id": it["id"], "event": "alarmed", "road": "trouble:receipts"})
    if asked and not dry:
        try:
            STATE.mkdir(parents=True, exist_ok=True)
            cache_path.write_text(json.dumps(asked), encoding="utf-8")
        except OSError:
            pass  # a lost throttle costs one more question to GitHub, never a receipt
    print("veil-sweep[1]{resent,settled,red,quiet,receipt_s,red_s,dry}:")
    print(f"  {resent},{settled},{red},{quiet},{RECEIPT_S},{RED_S},{q('yes' if dry else 'no')}")
    return 0  # red is a finding (the line above, the trouble panel), not a failed sweep


def main(argv: list[str]) -> int:
    if not argv:
        die("a verb is owed: send · steer · received · accepted · rework · status · wait · pending · sweep · owed · landed · drained")
    verb, rest = argv[0], argv[1:]
    if verb == "send":
        return cmd_send(rest)
    if verb in ANSWERS:
        return cmd_answer(verb, rest)
    table = {"drained": cmd_drained, "owed": cmd_owed, "landed": cmd_landed, "steer": cmd_steer, "status": cmd_status, "wait": cmd_wait, "pending": cmd_pending, "sweep": cmd_sweep}
    if verb in table:
        return table[verb](rest)
    die(f"unknown verb {verb}")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
