#!/usr/bin/env python3
"""decision.py — a decision is asked once (the engine of `decision.sh`, plan 388, on Urðr's store).

One decision is one file of events, appended to and never rewritten:
  open       <state>/<id>.decision             (the files the session head and the wake drain already count)
  answered   <state>/decisions/<id>.decision   (moved once, kept for ever)

  decision.sh check "<question>"                 has this been asked? exit 0 answered/closed · 3 open · 1 no
  decision.sh ask "<question>" --recommend "<answer>" --why "<reason>" [--kind product|judgement]
        [--change-if "<when>"] [--blocks <errand>]… [--by <who>] [--default-on YYYY-MM-DD] [--reversible]
        [--plan <n>]
                                                 answered: prints the answer (exit 0) · open: joins it (exit 3) ·
                                                 new: records it (exit 4). Every decision gets a default-on date
                                                 (7 days unless given) and is never reversible when it touches money,
                                                 a secret, a public repository or another person.
  decision.sh answer <id> "<answer>" --word "<where the operator said it>"
                                                 record the operator's answer and tell every errand it blocked
  decision.sh tell <id>                          tell the blocked errands again (the ones not yet reached)
  decision.sh list [--all] [--json] [--fleet] · show <id> · head [N]
  decision.sh sweep [--now YYYY-MM-DD] [--dry-run]
                                                 apply due reversible defaults (recording "applied by default") and
                                                 close decisions whose plan is built, shipped, done or retired
  decision.sh digest [--now YYYY-MM-DD] [--dry-run] [--force]
                                                 ONE daily Telegram digest: the head's top five, with buttons
  decision.sh answer … --on <machine>           the decision lives in that machine's ledger: answer it there

EVERY MACHINE KEEPS ITS OWN LEDGER. `list --fleet`, `head` and `digest` also read the others over ssh (the fleet
registry, hodd/data/fleet.json), and name the machine on each row. The head shows at most five, ranked: blocks a
worker, security, money, then age. The daily digest (bin/time/nornir-job-decision-digest.sh) is the one Telegram
message with buttons, from the real ledger only; a scratch ledger notifies nobody. The rest wait in the ledger.
  decision.sh seed [--dir <questions>]           group filed questions that are the same one; writes nothing

KINDS. `product` (a name, a default, a layout, a price): the asker may go on with its recommendation, which needs a
--change-if line; the merge or publish still waits. `judgement` (a threshold, a test, what counts as passing): never
chosen by an agent. It is the default.
"""
from __future__ import annotations

import fcntl
import json
import os
import re
import shlex
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ID = re.compile(r"D-\d{4,}")
SAME = 0.8  # share of words two questions must have in common; a missed match only asks twice
DEFAULT_DAYS = 7
HEAD_CAP = 5
CLOSED_PLAN_WORDS = {"retired", "built", "shipped", "done", "superseded", "closed", "complete", "completed",
                     "finished"}
SENSITIVE = {
    "secret": re.compile(r"\b(secrets?|keys?|tokens?|credentials?|passwords?|passphrases?|oauth|api[ -]?keys?|"
                         r"ssh[ -]?keys?|keystore|encrypt(?:ed|ion)?|vault|certificates?|authentication|"
                         r"authorization|auth)\b", re.I),
    "money": re.compile(r"\b(money|spend|spends|spent|spending|pay|pays|paid|payment|payments|bill|bills|billing|"
                        r"cost|costs|price|prices|pricing|invoice|invoices|subscription|subscriptions|charge|charges|"
                        r"refund|salary|purchase|purchases|buy|buying|expense|expenses|dollars?|usd|eur|euro|euros)\b",
                        re.I),
    "public": re.compile(r"\b(public[ -]repository|public[ -]repo|publish(?:ed|ing)?|make[ -]public|github|"
                         r"github[ -]actions|open[ -]source|upstream)\b", re.I),
    "person": re.compile(r"\b(another[ -]person|someone[ -]else|third[ -]party|clients?|customers?|employees?|"
                         r"recipients?|personal[ -]data|real[ -]name|people)\b", re.I),
}
STOP = set("a an the is are do does we i you it to of in on for or and be should shall can could would will this that "
           "with which what how please".split())


def state() -> Path:
    got = os.environ.get("DECISION_STATE") or os.environ.get("YMIR_STATE_DIR")
    if not got:
        raise SystemExit("decision: the state dir did not resolve (set YMIR_STATE_DIR)")
    return Path(got)


def stamp() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def today() -> date:
    raw = os.environ.get("DECISION_TODAY") or os.environ.get("YMIR_NOW") or ""
    if raw:
        try:
            return date.fromisoformat(raw[:10])
        except ValueError:
            pass
    return datetime.now(timezone.utc).date()


def sensitive_cats(d: dict) -> list[str]:
    blob = " ".join(str(d.get(k) or "") for k in ("question", "recommend", "why", "change_if"))
    return [cat for cat in ("secret", "money", "public", "person") if SENSITIVE[cat].search(blob)]


def plan_refs(d: dict) -> list[str]:
    refs = re.findall(r"\d+", str(d.get("plan") or ""))
    blob = " ".join(str(d.get(k) or "") for k in ("question", "why", "change_if"))
    refs += re.findall(r"\bplan\s+(\d+)\b", blob, re.I)
    return list(dict.fromkeys(refs))


def plans_root() -> Path | None:
    raw = os.environ.get("DECISION_PLANS_DIR")
    if raw:
        return Path(raw)
    home = os.environ.get("DECISION_HOME")
    return Path(home) / "svartalfaheim" if home else None


def plan_status(ref: str) -> tuple[str, Path] | None:
    root = plans_root()
    if not root or not root.exists():
        return None
    patterns = [f"{ref}-*.md"]
    if ref.isdigit():
        patterns += [f"{int(ref):03d}-*.md", f"{int(ref):04d}-*.md"]
    paths = []
    for pattern in patterns:
        paths += sorted(root.rglob(pattern))
    for path in dict.fromkeys(paths):
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        got = re.search(r"^Status:\s*(.+)$", text, re.M)
        if got:
            return got.group(1).strip().lower(), path
    return None


def rank_key(d: dict) -> tuple:
    cats = sensitive_cats(d)
    if d.get("blocks"):
        tier = 0
    elif "secret" in cats:
        tier = 1
    elif "money" in cats:
        tier = 2
    else:
        tier = 3
    return (tier, -len(d.get("blocks") or []), str(d.get("at") or "0000"), str(d.get("id") or ""))


def words(text: str) -> set[str]:
    return {w[:-1] if len(w) > 3 and w.endswith("s") and not w.endswith("ss") else w
            for w in re.findall(r"[^\W_]+", (text or "").lower()) if w not in STOP}


def same(a: str, b: str) -> bool:
    x, y = words(a), words(b)
    if not x or not y:
        return False
    # a different number is a different decision (pull request 12 is not pull request 13)
    if {w for w in x if any(c.isdigit() for c in w)} != {w for w in y if any(c.isdigit() for c in w)}:
        return False
    return len(x & y) / len(x | y) >= SAME


def read(path: Path) -> dict:
    d: dict = {"id": path.stem, "path": path, "blocks": [], "told": [], "status": "open", "asked_as": [],
               "default_on": "", "reversible": False, "by_default": False, "pointer": ""}
    for line in path.read_text(encoding="utf-8").splitlines():
        try:
            e = json.loads(line)
        except ValueError:
            continue
        kind = e.pop("event", "")
        if kind == "asked":
            d.update({k: v for k, v in e.items() if k != "blocks"})
            d["asked_as"].append(e.get("question", ""))
        elif kind == "joined":
            d["asked_as"].append(e.get("question", ""))
        elif kind == "answered":
            d.update(status="answered", answer=e.get("answer"), answered_at=e.get("at"), word=e.get("word"),
                     by_default=bool(e.get("by_default")))
        elif kind == "closed":
            d.update(status="closed", closed_at=e.get("at"), pointer=e.get("pointer", ""),
                     closed_reason=e.get("reason", ""))
        elif kind == "told":
            d["told"].append(e.get("errand"))
        d["blocks"] += [b for b in e.get("blocks", []) if b not in d["blocks"]]
    return d


def every() -> list[dict]:
    found = [p for d in (state(), state() / "decisions") if d.is_dir() for p in d.glob("D-*.decision")]
    return sorted((read(p) for p in found), key=lambda d: int(d["id"][2:]))


def match(question: str) -> dict | None:
    hits = [d for d in every() if any(same(question, q) for q in d["asked_as"])]
    # an answer or a closed plan already settled beats an open twin
    for status in ("answered", "closed"):
        found = next((d for d in hits if d["status"] == status), None)
        if found:
            return found
    return hits[0] if hits else None


def append(path: Path, event: str, **fields: object) -> None:
    with open(path, "a", encoding="utf-8") as fh:
        fh.write(json.dumps({"event": event, "at": stamp(), **fields}, ensure_ascii=False) + "\n")


def locked():
    state().mkdir(parents=True, exist_ok=True)
    lock = open(state() / ".decision.lock", "w")
    fcntl.flock(lock, fcntl.LOCK_EX)
    return lock


def opts(args: list[str]) -> tuple[list[str], dict]:
    words_, got, i = [], {"blocks": []}, 0
    while i < len(args):
        a = args[i]
        if a in ("--all", "--json", "--fleet", "--reversible", "--dry-run", "--force", "--local"):
            got[a[2:].replace("-", "_")], i = True, i + 1
        elif a.startswith("--"):
            if i + 1 >= len(args):
                raise SystemExit(f"decision: {a} needs a value")
            if a == "--blocks":
                got["blocks"].append(args[i + 1])
            else:
                got[a[2:].replace("-", "_")] = args[i + 1]
            i += 2
        else:
            words_.append(a)
            i += 1
    return words_, got


def say(d: dict) -> None:
    if d["status"] == "answered":
        suffix = f" — applied by default on {d.get('default_on', '')}" if d.get("by_default") else ""
        print(f"{d['id']} answered {d['answered_at'][:10]}: {d['answer']}{suffix}")
        print(f"  question: {d['question']}\n  use it and cite {d['id']}")
        return
    if d["status"] == "closed":
        print(f"{d['id']} closed: {d.get('pointer') or 'its plan is built or retired'}")
        print(f"  question: {d['question']}")
        return
    print(f"{d['id']} open: {d['question']}")
    print(f"  recommended: {d['recommend']} — {d['why']}")
    cats = sensitive_cats(d)
    if d.get("reversible") and not cats and d.get("default_on"):
        print(f"  default-on: {d['default_on']} — the recommendation applies then if unanswered (reversible)")
    else:
        why = "not marked reversible"
        if cats:
            why = "touches " + ", ".join(cats) + "; never defaults"
        print(f"  default-on: {d.get('default_on') or 'none'} — no automatic default ({why})")
    if d.get("kind") == "product":
        print(f"  product value: go on with the recommendation, cite {d['id']}; change if {d.get('change_if')}. "
              f"The merge or publish waits.")
    else:
        print(f"  judgement value: do not choose it. Cite {d['id']} and carry on around it.")


sys.path.insert(0, str(ROOT / "bin" / "fleet"))
import room  # noqa: E402 — the one reader of the fleet registry and of a machine's ssh road


def me() -> str:
    return room.this_host()


def roads() -> dict[str, str]:
    """machine → ssh road, for every other working machine of the fleet. No home or no registry: none."""
    home = os.environ.get("DECISION_HOME") or ""
    hosts = room.registry(home) if home or os.environ.get("YMIR_FLEET_REGISTRY") else {}
    return {h: room.road_of(hosts[h]) for h in room.fleet_hosts(hosts, me()) if h != me()} if hosts else {}


def remote(road: str, args: list[str], wait: float) -> subprocess.CompletedProcess:
    line = "bash ~/ymir-runtime/bin/agents/decision.sh " + shlex.join(args)
    return subprocess.run([os.environ.get("DECISION_SSH") or "ssh", "-o", "BatchMode=yes", "-o",
                           f"ConnectTimeout={max(1, int(wait) - 1)}", road, line],
                          capture_output=True, text=True, timeout=wait, stdin=subprocess.DEVNULL)


def elsewhere(args: list[str], wait: float) -> tuple[list[dict], list[str]]:
    """(open decisions of the other machines, the machines that did not answer). All asked at once."""
    hosts = roads()
    if not hosts:
        return [], []

    def ask(host: str) -> tuple[str, list[dict] | None]:
        try:
            done = remote(hosts[host], ["list", "--json", *args], wait)
            return host, json.loads(done.stdout) if done.returncode == 0 else None
        except (subprocess.TimeoutExpired, OSError, ValueError):
            return host, None

    rows, silent = [], []
    with ThreadPoolExecutor(len(hosts)) as pool:
        for host, got in pool.map(ask, sorted(hosts)):
            if got is None:
                silent.append(host)
            else:
                rows += [{**d, "machine": host} for d in got]
    return rows, silent


def who_label(d: dict) -> str:
    return f"{d['id']}@{d['machine']}" if d.get("machine") else d["id"]


def open_rows(with_fleet: bool, wait: float) -> tuple[list[dict], list[str]]:
    rows = [d for d in every() if d["status"] == "open"]
    if not with_fleet:
        return rows, []
    far, silent = elsewhere([], wait)
    return rows + far, silent


def head_line(d: dict) -> str:
    line = f"  {who_label(d)} {d['question'][:90]} → recommended: {d['recommend'][:60]}"
    if d.get("blocks"):
        line += f" · blocks {len(d['blocks'])}"
    cats = sensitive_cats(d)
    if d.get("reversible") and not cats and d.get("default_on"):
        line += f" · default-on {d['default_on']}"
    else:
        line += " · no default"
    return line


def notify_door() -> str:
    door = os.environ.get("DECISION_NOTIFY_DOOR")
    real = os.environ.get("DECISION_HOME_STATE")
    if not door and real and os.path.realpath(real) == os.path.realpath(state()):
        door = str(ROOT / "bin" / "notify" / "send.sh")
    return door


def cmd_check(args: list[str]) -> int:
    if len(args) != 1:
        print('usage: decision.sh check "<question>"', file=sys.stderr)
        return 2
    d = match(args[0])
    if not d:
        print("not in the ledger")
        return 1
    say(d)
    return 0 if d["status"] in ("answered", "closed") else 3


def cmd_ask(args: list[str]) -> int:
    w, o = opts(args)
    if len(w) != 1 or not w[0].strip():
        print('usage: decision.sh ask "<question>" --recommend "<answer>" --why "<reason>" [--kind …]', file=sys.stderr)
        return 2
    question = " ".join(w[0].split())
    kind = o.get("kind", "judgement")
    by = o.get("by") or os.environ.get("YMIR_ERRAND_ID") or "unnamed"
    with locked():
        d = match(question)
        if d:
            if d["status"] == "open":
                new = [b for b in o["blocks"] if b not in d["blocks"]]
                if new or question not in d["asked_as"]:
                    append(d["path"], "joined", question=question, blocks=new, by=by)
            say(read(d["path"]))
            return 0 if d["status"] in ("answered", "closed") else 3
        if not o.get("recommend") or not o.get("why"):
            print("decision: a new decision comes with --recommend and --why: a question without one is a design "
                  "session somebody has to schedule", file=sys.stderr)
            return 2
        if kind not in ("product", "judgement"):
            print("decision: --kind is product or judgement", file=sys.stderr)
            return 2
        if kind == "product" and not o.get("change_if"):
            print("decision: a product value you go on with needs --change-if", file=sys.stderr)
            return 2
        cats = sensitive_cats({"question": question, "recommend": o["recommend"], "why": o["why"],
                               "change_if": o.get("change_if", "")})
        reversible = bool(o.get("reversible"))
        if reversible and cats:
            print(f"decision: --reversible refused — this decision touches {', '.join(cats)}; money, secrets, "
                  f"a public repository and another person never default", file=sys.stderr)
            return 2
        if o.get("default_on"):
            try:
                due = date.fromisoformat(str(o["default_on"]))
            except ValueError:
                print("decision: --default-on needs a date as YYYY-MM-DD", file=sys.stderr)
                return 2
        else:
            due = today() + timedelta(days=DEFAULT_DAYS)
        number = max([int(x["id"][2:]) for x in every()] + [0]) + 1
        path = state() / f"D-{number:04d}.decision"
        append(path, "asked", question=question, recommend=o["recommend"], why=o["why"], kind=kind,
               change_if=o.get("change_if", ""), blocks=o["blocks"], by=by,
               default_on=due.isoformat(), reversible=reversible, plan=o.get("plan", ""))
    say(read(path))
    return 4


def deliver(d: dict) -> int:
    answer_door = os.environ.get("DECISION_ANSWER_DOOR") or str(ROOT / "bin" / "agents" / "eindri-answer.sh")
    tell_door = os.environ.get("DECISION_TELL_DOOR") or str(ROOT / "bin" / "fleet" / "fleet-tell.sh")
    line = f"Decision {d['id']} is answered: {d['answer']} (the question: {d['question']})"
    failed = 0
    rows = []
    for errand in [b for b in d["blocks"] if b not in d["told"]]:
        r = subprocess.run(["bash", answer_door, errand, line], capture_output=True, text=True, timeout=120)
        if r.returncode == 3:  # it filed no question of its own: the one road for talking to an agent
            r = subprocess.run(["bash", tell_door, "--to", errand, line], capture_output=True, text=True, timeout=120)
        ok = r.returncode == 0
        if ok:
            append(d["path"], "told", errand=errand)
        failed += not ok
        rows.append((errand, "yes" if ok else "no"))
    print(f"told[{len(rows)}]{{errand,reached}}:")
    for errand, ok in rows:
        print(f'  "{errand}","{ok}"')
    if failed:
        print(f"decision: {failed} errand(s) not reached — the answer is recorded; run: decision.sh tell {d['id']}",
              file=sys.stderr)
    return 1 if failed else 0


def one(ident: str) -> dict:
    d = next((x for x in every() if x["id"] == ident), None) if ID.fullmatch(ident) else None
    if not d:
        raise SystemExit(f"decision: no decision '{ident}'")
    return d


def cmd_answer(args: list[str]) -> int:
    w, o = opts(args)
    on = o.pop("on", "")
    if on and on != me():
        road = roads().get(on)
        if not road:
            print(f"decision: no road to '{on}' in the fleet registry", file=sys.stderr)
            return 1
        rest = [a for i, a in enumerate(args) if a != "--on" and (i == 0 or args[i - 1] != "--on")]
        done = remote(road, ["answer", *rest], 150)
        print(done.stdout, end="")
        print(done.stderr, end="", file=sys.stderr)
        return done.returncode
    if len(w) != 2 or not w[1].strip():
        print('usage: decision.sh answer <id> "<answer>" --word "<where the operator said it>"', file=sys.stderr)
        return 2
    if not o.get("word", "").strip():
        print("decision: an agent never answers for the operator — name where the answer was given with --word",
              file=sys.stderr)
        return 2
    with locked():
        d = one(w[0])
        if d["status"] == "answered":
            print(f"decision: {d['id']} is already answered ({d['answer']}); a new answer is a new decision that "
                  f"cites it", file=sys.stderr)
            return 1
        if d["status"] == "closed":
            print(f"decision: {d['id']} is already closed ({d.get('pointer') or 'its plan is built or retired'})",
                  file=sys.stderr)
            return 1
        append(d["path"], "answered", answer=" ".join(w[1].split()), word=o["word"])
        kept = state() / "decisions" / d["path"].name
        kept.parent.mkdir(exist_ok=True)
        d["path"].rename(kept)
    print(f"{d['id']} answered")
    return deliver(read(kept))


def cmd_tell(args: list[str]) -> int:
    if len(args) != 1:
        print("usage: decision.sh tell <id>", file=sys.stderr)
        return 2
    d = one(args[0])
    if d["status"] != "answered":
        print(f"decision: {d['id']} is not answered yet", file=sys.stderr)
        return 1
    return deliver(d)


def plain(d: dict) -> dict:
    return {k: v for k, v in d.items() if k != "path"}


def cmd_list(args: list[str]) -> int:
    _, o = opts(args)
    rows = [d for d in every() if o.get("all") or d["status"] == "open"]
    if o.get("fleet"):
        rows = [{**d, "machine": me()} for d in rows]
        far, silent = elsewhere(["--all"] if o.get("all") else [], 12)
        rows += far
        if silent:
            print(f"decision: not read (no answer): {', '.join(silent)}", file=sys.stderr)
    if o.get("json"):
        print(json.dumps([plain(d) for d in rows], ensure_ascii=False))
        return 0
    print(f"decisions[{len(rows)}]{{id,status,kind,question,recommended,blocks}}:")
    for d in rows:
        cells = (d["id"] + (f"@{d['machine']}" if d.get("machine") else ""), d["status"], d.get("kind"), d.get("question"), d.get("recommend"), " ".join(d["blocks"]))
        print("  " + ",".join('"' + str(c).replace('"', "'") + '"' for c in cells))
    return 0


def cmd_show(args: list[str]) -> int:
    if len(args) != 1:
        print("usage: decision.sh show <id>", file=sys.stderr)
        return 2
    print(json.dumps(plain(one(args[0])), indent=2, ensure_ascii=False))
    return 0


def cmd_head(args: list[str]) -> int:
    most = HEAD_CAP
    if args:
        try:
            most = max(1, min(int(args[0]), HEAD_CAP))
        except ValueError:
            print("usage: decision.sh head [N]  (N is capped at five)", file=sys.stderr)
            return 2
    rows, _silent = open_rows(True, 3)
    ranked = sorted(rows, key=rank_key)
    for d in ranked[:most]:
        print(head_line(d))
    if len(ranked) > most:
        print(f"  … {len(ranked) - most} more: bin/agents/decision.sh list --fleet")
    return 0


def cmd_sweep(args: list[str]) -> int:
    _, o = opts(args)
    if o.get("now"):
        try:
            now = date.fromisoformat(str(o["now"]))
        except ValueError:
            print("decision: --now needs a date as YYYY-MM-DD", file=sys.stderr)
            return 2
    else:
        now = today()
    dry = bool(o.get("dry_run"))
    applied: list[tuple[dict, str]] = []
    closed: list[tuple[dict, str]] = []
    kept: list[dict] = []
    deliveries: list[dict] = []
    with locked():
        for d in [x for x in every() if x["status"] == "open"]:
            pointer = ""
            for ref in plan_refs(d):
                found = plan_status(ref)
                if found and found[0].split()[0].strip("*") in CLOSED_PLAN_WORDS:
                    pointer = f"plan {ref} is {found[0]} ({found[1].name})"
                    break
            if pointer:
                closed.append((d, pointer))
                if not dry:
                    append(d["path"], "closed", pointer=pointer, reason="plan closed")
                    kept_path = state() / "decisions" / d["path"].name
                    kept_path.parent.mkdir(exist_ok=True)
                    d["path"].rename(kept_path)
                continue
            cats = sensitive_cats(d)
            if d.get("reversible") and not cats and d.get("default_on") and d["default_on"] <= now.isoformat():
                applied.append((d, d["recommend"]))
                if not dry:
                    append(d["path"], "answered", answer=d["recommend"],
                           word=f"applied by default on {d['default_on']}", by_default=True)
                    kept_path = state() / "decisions" / d["path"].name
                    kept_path.parent.mkdir(exist_ok=True)
                    d["path"].rename(kept_path)
                    deliveries.append(read(kept_path))
            else:
                kept.append(d)
    action = ("would-apply", "would-close") if dry else ("applied", "closed")
    print(f"sweep[{len(applied) + len(closed)}]{{action,id,detail}}:")
    for d, answer in applied:
        print(f'  "{action[0]}","{d["id"]}","default-on {d.get("default_on", "")} → {answer}"')
    for d, pointer in closed:
        print(f'  "{action[1]}","{d["id"]}","{pointer}"')
    print(f"kept[{len(kept)}]{{id,default_on,reversible}}:")
    for d in kept:
        print(f'  "{d["id"]}","{d.get("default_on", "")}","{bool(d.get("reversible"))}"')
    failed = 0
    for d in deliveries:
        failed += deliver(d)
    return 1 if failed else 0


def cmd_digest(args: list[str]) -> int:
    _, o = opts(args)
    if o.get("now"):
        try:
            now = date.fromisoformat(str(o["now"]))
        except ValueError:
            print("decision: --now needs a date as YYYY-MM-DD", file=sys.stderr)
            return 2
    else:
        now = today()
    rows, _silent = open_rows(not o.get("local"), 12)
    shown = sorted(rows, key=rank_key)[:HEAD_CAP]
    if not shown:
        print("digest[0]: nothing waits on the operator")
        return 0
    lines = [f"Decisions waiting on you: {len(rows)} open, showing {len(shown)}."]
    buttons = []
    for n, d in enumerate(shown, 1):
        cats = sensitive_cats(d)
        if d.get("reversible") and not cats and d.get("default_on"):
            due = f"default {d['default_on']} (reversible)"
        else:
            due = f"no default ({'touches ' + ', '.join(cats) if cats else 'not reversible'})"
        lines.append(f"{n}. {who_label(d)} {d['question'][:100]} → {d.get('recommend', '')[:60]} · {due}")
        at = f"{d['id']}@{d.get('machine') or me()}"
        buttons.append(f"✅ Take {d['id']} recommendation|{at}: take the recommendation, decision.sh answer")
    if len(rows) > len(shown):
        lines.append(f"… {len(rows) - len(shown)} more wait in the ledger: bin/agents/decision.sh list --fleet")
    message = "\n".join(lines)
    if o.get("dry_run"):
        print(f"digest[{len(shown)}]{{id,machine}}:")
        for d in shown:
            print(f'  "{d["id"]}","{d.get("machine") or me()}"')
        print(message)
        for b in buttons:
            print(f"  button: {b}")
        return 0
    marker = state() / ".decision-digest"
    if not o.get("force") and marker.exists() and marker.read_text(encoding="utf-8").strip() == now.isoformat():
        print(f"digest: already sent today ({now.isoformat()})")
        return 0
    door = notify_door()
    if not door:
        print("digest: no notify door — a scratch ledger notifies nobody", file=sys.stderr)
        return 0
    argv = ["bash", door, "--source", "errand", "--severity", "INFO", "--ask", "--key",
            f"decision:digest:{now.isoformat()}", "--message", message]
    for b in buttons:
        argv += ["--button", b]
    try:
        done = subprocess.run(argv, capture_output=True, text=True, timeout=45, stdin=subprocess.DEVNULL)
    except (subprocess.TimeoutExpired, OSError) as error:
        print(f"digest: the operator was not messaged ({error})", file=sys.stderr)
        return 1
    if done.returncode:
        print(f"digest: the operator was not messaged (send.sh exit {done.returncode})", file=sys.stderr)
        return 1
    marker.write_text(now.isoformat() + "\n", encoding="utf-8")
    print(f"digest[{len(shown)}]: sent {len(shown)} decision(s) for {now.isoformat()}")
    return 0


def cmd_seed(args: list[str]) -> int:
    _, o = opts(args)
    box = Path(o.get("dir") or state() / "eindri-questions")
    groups: list[tuple[str, list[str]]] = []
    for f in sorted(box.glob("*.md")):
        first = next((l.strip().lstrip("# ") for l in f.read_text(encoding="utf-8", errors="replace").splitlines()
                      if l.strip()), "")
        if not first:
            continue
        group = next((g for g in groups if same(first, g[0])), None)
        if group:
            group[1].append(f.stem)
        else:
            groups.append((first, [f.stem]))
    total = sum(len(g[1]) for g in groups)
    print(f"seed[1]{{question_files,distinct}}:\n  {total},{len(groups)}")
    print(f"candidates[{len(groups)}]{{errands,first_line,in_ledger}}:")
    for text, errands in sorted(groups, key=lambda g: -len(g[1])):
        known = match(text)
        print(f'  "{" ".join(errands)}","{text[:140].replace(chr(34), chr(39))}","{known["id"] if known else "no"}"')
    return 0


def main(argv: list[str]) -> int:
    verbs = {"check": cmd_check, "ask": cmd_ask, "answer": cmd_answer, "tell": cmd_tell, "list": cmd_list,
             "show": cmd_show, "head": cmd_head, "seed": cmd_seed, "sweep": cmd_sweep, "digest": cmd_digest}
    if argv and argv[0] in verbs:
        return verbs[argv[0]](argv[1:])
    print(__doc__)
    return 0 if argv[:1] in (["-h"], ["--help"]) else 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
