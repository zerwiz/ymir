#!/usr/bin/env python3
# card:
#   id: cheap-step
#   name: The cheap step on the local model
#   does: run one small reading step (triage a change, summarise a report, classify a wake, propose a fix line, read a canary) on the fleet's own local model instead of a cloud one, and keep a usage ledger
#   when: a step needs a few lines of reading and no judgement; save cloud tokens; route a wake, a report or a canary to the local model
#   run: printf '%s' "<text>" | bin/model/cheap-step.py summarise
#   effect: read, network
#   test: bin/model/tests/test_cheap_step.sh
#   reason: plan 429 measure 3 — most of the night's cloud spend was ordinary reading that the local llama-swap models do at no token cost
# end card
"""cheap-step.py — one small step on the fleet's own local model (plan 429, measure 3).

  printf '<text>' | cheap-step.py <task> [--model M] [--max-chars N]
  cheap-step.py --tasks | --ledger [--since <epoch>] | --check

Tasks (a step reads text and answers a few lines; the answer is ADVISORY — a judge or the caller decides):
  triage         which area a change touches: one of docs · code · config · unclear
  summarise      a report in at most five short lines
  classify-wake  one of report · noise  (never `voice`: only the operator's own channels speak as voice, P-0176)
  propose-line   one line that might fix the problem named (a proposal, never a patch)
  read-canary    what the canary's output says, in two lines

The bounds no saving may cross (plan 429, "still secure"):
  · A secret never enters the prompt: the text is scanned first and the step is REFUSED (exit 3), the text never sent.
  · The endpoint is the fleet's own rail (bin/model/rail-resolve.sh) and must be loopback or a tailnet address
    — never a third-party host (exit 3 otherwise).
  · A local model never approves: there is no approve/verdict/seal task, and a result is clamped to its task's
    labels (a triage of a gate or rule path is still the judge's, never this step's).
  · The ledger (state/cheap-steps.jsonl) keeps counts and the model, never the text.
  · No model named here: the families a machine prefers are read from the home's config/cheap-steps.json
    (`{"families": ["<prefix>", ...]}`); a machine with none, or with none of them served, answers exit 4 and the
    caller keeps its cloud road (Haiku by the tier map).

Env: YMIR_CHEAP_URL overrides the rail URL (still bound by the loopback/tailnet rule) · LLAMA_SWAP_API_KEY is the
key REFERENCE read at call time, never printed · YMIR_CHEAP_TIMEOUT seconds (default 60).
Exit: 0 answered · 2 usage · 3 refused (a secret in the text, or an endpoint off the fleet) · 4 no local model answered
(the caller falls back).
"""
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("cheap-step.py — one small step on the fleet's own local model, advisory only, no secret ever sent")
    raise SystemExit(0)
import ipaddress
import json
import os
import re
import subprocess
import sys
import time
import urllib.request
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parent.parent.parent

TASKS = {
    "triage": ("Name the area this change touches. Answer with exactly one word: docs, code, config or unclear.",
               {"docs", "code", "config", "unclear"}, "unclear"),
    "summarise": ("Summarise this report in at most five short lines. State facts only; add nothing.", None, ""),
    "classify-wake": ("Classify this wake. Answer with exactly one word: report (a routine notice) or noise "
                      "(a repeat that changes nothing).", {"report", "noise"}, "report"),
    "propose-line": ("Propose ONE line that might fix the problem described. It is a proposal for a reviewer, "
                     "not a patch. Answer with that one line.", None, ""),
    "read-canary": ("Say in two short lines what this canary output reports: what ran and whether it passed.", None, ""),
}

SECRET = [
    r"-----BEGIN [A-Z ]*PRIVATE KEY-----", r"\bsk-[A-Za-z0-9_-]{16,}", r"\bgh[pousr]_[A-Za-z0-9]{20,}",
    r"\bgithub_pat_[A-Za-z0-9_]{20,}", r"\bAKIA[0-9A-Z]{16}\b", r"\bxox[abprs]-[A-Za-z0-9-]{10,}",
    r"\bAIza[0-9A-Za-z_-]{30,}", r"(?i)\bbearer\s+[A-Za-z0-9._~+/=-]{20,}",
    r"(?i)\b[A-Z0-9_]*(SECRET|TOKEN|PASSWORD|PASSWD|API_?KEY|PRIVATE_?KEY)[A-Z0-9_]*\s*[=:]\s*['\"]?[^\s'\"<>$]{8,}",
    r"\b\d{6,}:[A-Za-z0-9_-]{30,}\b",          # a Telegram bot token
    r"(?i)://[^/\s:@]+:[^/\s@]{4,}@",           # a password inside a URL
]


def refuse(msg, code=3):
    print(f"cheap-step: {msg}", file=sys.stderr)
    raise SystemExit(code)


def has_secret(text):
    return any(re.search(p, text) for p in SECRET)


def on_fleet(url):
    """Loopback, a tailnet address (100.64.0.0/10, fd7a:115c:a1e0::/48) or a *.ts.net name — nothing else."""
    host = urlparse(url).hostname or ""
    if host in ("localhost",) or host.endswith(".ts.net"):
        return True
    try:
        ip = ipaddress.ip_address(host)
    except ValueError:
        return False
    return ip.is_loopback or ip in ipaddress.ip_network("100.64.0.0/10") or ip in ipaddress.ip_network("fd7a:115c:a1e0::/48")


def state_dir():
    d = os.environ.get("YMIR_STATE_DIR")
    if d:
        return Path(d)
    out = subprocess.run(["bash", "-c", f'. "{ROOT}/bin/vault/hoard-lib.sh" >/dev/null 2>&1; ymir_home_root H 2>/dev/null; printf %s "$H"'],
                         capture_output=True, text=True).stdout.strip() or os.environ.get("YMIR_HOME", "")
    return Path(out) / "state" if out else None


def home_dir():
    st = state_dir()
    return st.parent if st else None


def families():
    h = home_dir()
    try:
        doc = json.loads((h / "config" / "cheap-steps.json").read_text())
        return [f for f in doc.get("families", []) if isinstance(f, str) and f]
    except (OSError, ValueError, AttributeError, TypeError):
        return []


def rail():
    """→ (base url, [served models]) from the fleet's one resolver, or the override."""
    url, models = os.environ.get("YMIR_CHEAP_URL", ""), []
    out = subprocess.run(["bash", str(ROOT / "bin/model/rail-resolve.sh"), "resolve", "--json"], capture_output=True, text=True)
    try:
        serving = json.loads(out.stdout).get("serving") or {}
        url = url or serving.get("url") or ""
        models = serving.get("models") or []
    except ValueError:
        pass
    return url.rstrip("/"), models


def pick(served, wanted, forced=""):
    if forced:
        return forced
    for fam in wanted:
        for m in served:
            if m.startswith(fam) and "embed" not in m:
                return m
    return ""


def ledger_path():
    st = state_dir()
    return (st / "cheap-steps.jsonl") if st else None


def note(row):
    p = ledger_path()
    if not p:
        return
    try:
        p.parent.mkdir(parents=True, exist_ok=True)
        with open(p, "a") as f:
            f.write(json.dumps(row) + "\n")
    except OSError:
        pass


def clamp(task, text):
    _, labels, default = TASKS[task]
    if labels is None:
        return " ".join(text.split())[:600] if task == "propose-line" else text.strip()[:900]
    words = re.findall(r"[a-z]+", text.lower())
    return next((w for w in words if w in labels), default)


def run(task, text, forced="", max_chars=12000):
    if has_secret(text):
        refuse("the text carries what looks like a secret — nothing was sent (a secret never enters a prompt)")
    url, served = rail()
    if not url:
        refuse("no local rail answers — keep the cloud road", 4)
    if not on_fleet(url):
        refuse(f"{urlparse(url).hostname} is not loopback or a tailnet address — a local step never leaves the fleet")
    model = pick(served, families(), forced)
    if not model:
        refuse("no preferred local model is served here (config/cheap-steps.json) — keep the cloud road", 4)
    prompt, _, _ = TASKS[task]
    body = json.dumps({"model": model, "temperature": 0.1, "max_tokens": 400, "messages": [
        {"role": "system", "content": prompt}, {"role": "user", "content": text[:max_chars]}]}).encode()
    req = urllib.request.Request(url + "/chat/completions", data=body, headers={
        "Content-Type": "application/json", "Authorization": "Bearer " + os.environ.get("LLAMA_SWAP_API_KEY", "none")})
    t0, row = time.time(), {"ts": int(time.time()), "task": task, "model": model, "host": urlparse(url).hostname, "in_chars": len(text)}
    try:
        with urllib.request.urlopen(req, timeout=int(os.environ.get("YMIR_CHEAP_TIMEOUT", "60"))) as r:
            doc = json.loads(r.read())
        out = clamp(task, doc["choices"][0]["message"]["content"] or "")
        if not out:
            raise ValueError("empty answer")
    except Exception as e:  # any failure is the caller's cue to keep its cloud road; the text is never logged
        note({**row, "ok": False, "ms": int((time.time() - t0) * 1000), "error": type(e).__name__})
        refuse(f"the local model did not answer ({type(e).__name__}) — keep the cloud road", 4)
    use = doc.get("usage") or {}
    note({**row, "ok": True, "out_chars": len(out), "prompt_tokens": use.get("prompt_tokens"),
          "completion_tokens": use.get("completion_tokens"), "ms": int((time.time() - t0) * 1000)})
    return out


def ledger(since=0):
    p, rows = ledger_path(), []
    try:
        rows = [json.loads(l) for l in p.read_text().splitlines() if l.strip()]
    except (OSError, ValueError, AttributeError):
        pass
    rows = [r for r in rows if r.get("ts", 0) >= since]
    ok = [r for r in rows if r.get("ok")]
    return {"steps": len(rows), "answered": len(ok), "fell_back": len(rows) - len(ok),
            "prompt_tokens": sum(r.get("prompt_tokens") or 0 for r in ok),
            "completion_tokens": sum(r.get("completion_tokens") or 0 for r in ok)}


def main(argv):
    if not argv:
        print(__doc__)
        return 2
    if argv[0] == "--tasks":
        for t, (p, labels, _) in TASKS.items():
            print(f"{t}\t{'|'.join(sorted(labels)) if labels else 'free text'}")
        return 0
    if argv[0] == "--ledger":
        since = int(argv[argv.index("--since") + 1]) if "--since" in argv else 0
        print(json.dumps(ledger(since)))
        return 0
    if argv[0] == "--check":
        url, served = rail()
        m = pick(served, families())
        print(f"cheap-step[1]{{rail,fleet,model}}:\n  \"{urlparse(url).hostname or 'none'}\",\"{'yes' if url and on_fleet(url) else 'no'}\",\"{m or 'none'}\"")
        return 0 if (url and on_fleet(url) and m) else 4
    task = argv[0]
    if task not in TASKS:
        refuse(f"unknown task {task!r} — {', '.join(TASKS)} (there is no approving task: a local model only proposes)", 2)
    forced, max_chars, rest = "", 12000, argv[1:]
    while rest:
        if rest[0] == "--model" and len(rest) > 1:
            forced, rest = rest[1], rest[2:]
        elif rest[0] == "--max-chars" and len(rest) > 1 and rest[1].isdigit():
            max_chars, rest = int(rest[1]), rest[2:]
        else:
            refuse(f"unexpected {rest[0]!r}", 2)
    text = sys.stdin.read()
    if not text.strip():
        refuse("nothing on stdin to read", 2)
    print(run(task, text, forced, max_chars))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
