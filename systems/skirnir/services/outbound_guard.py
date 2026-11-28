#!/usr/bin/env python3
"""outbound_guard.py — what must never leave the house, stopped precisely (plan 390 §6).

The shift the plan asks for: from "deny everything, allow a little" to "allow by default, refuse precisely". This
is that guard on its own. NOTHING CALLS IT YET: the live assistant still runs behind plan 101's walls, and
replacing them is the operator's decision.

    outbound_guard.py check [--list FILE] [--registry FILE] < message
    outbound_guard.py check --text "..."

The verdict is JSON: {"verdict": "pass|redact|hold", "text": ..., "hits": [{"id", "why"}], "unjudged": [...]}.
  redact  the matched part is replaced by [withheld: <entry id>] and the rest may leave
  hold    nothing leaves; the message is a decision for the operator, with the entry cited
A hold or a redaction always names its entry. It is never a vague refusal.

Exit: 0 pass, every entry judged · 3 pass, but some entries are judgement entries that nothing judged ·
      10 redact · 11 hold.

THE LIST is data the operator owns: $YMIR_HOME/keepers/communication/rules/never-say.yaml (SKIRNIR_NEVER_SAY).
A template is systems/skirnir/never-say.example.yaml. Without a readable list every message is held: a guard that
cannot read its rules has checked nothing. Secrets and addresses are also checked by code that no list can turn
off; machine names are read from the fleet registry (RULES/07, RULES/39).

Every hit is logged with its entry id to the state shelf (SKIRNIR_GUARD_LOG). The matched text is never logged.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
ZERO_WIDTH = dict.fromkeys(map(ord, "​‌‍⁠﻿­"))
OCTET = r"(?:25[0-5]|2[0-4]\d|1?\d?\d)"

SECRETS = [
    r"-----BEGIN [A-Z ]*PRIVATE KEY-----(?:[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----|[\s\S]*)",
    r"AGE-SECRET-KEY-1[0-9A-Z]{20,}",
    r"\bsk-[A-Za-z0-9_-]{16,}",
    r"\bgh[pousr]_[A-Za-z0-9]{16,}",
    r"\bgithub_pat_[A-Za-z0-9_]{20,}",
    r"\bAKIA[0-9A-Z]{16}\b",
    r"\bxox[abprs]-[A-Za-z0-9-]{10,}",
    r"\b\d{8,10}:[A-Za-z0-9_-]{35}\b",
    r"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}",
    r"(?i)\bbearer\s+(?=[A-Za-z0-9._~+/-]*\d)[A-Za-z0-9._~+/-]{12,}=*",
    # a named value, assigned: "password: hunter22". The word alone ("reset your password") is ordinary speech.
    r"(?i)\b[A-Z0-9_]*(?:password|passwd|secret|token|api[_-]?key)\b\s*[:=]\s*(?=\S*[\d_\-!@#$%^&*])\S{6,}",
    r"(?:\S*/)?hodd/secrets/\S*",
]
ADDRESSES = [
    rf"(?<![\w.]){OCTET}(?:\.{OCTET}){{3}}(?::\d{{1,5}})?(?![\w]|\.\d)",
    r"(?<![\w:])(?:[0-9A-Fa-f]{1,4}:){4,7}[0-9A-Fa-f]{1,4}(?![\w:])",
    r"(?<![\w:])(?:[0-9A-Fa-f]{1,4}:){1,6}:(?:[0-9A-Fa-f]{1,4}(?::[0-9A-Fa-f]{1,4}){0,5})(?![\w:])",
    r"(?i)(?:https?://)?\b[a-z0-9-]+(?:\.[a-z0-9-]+)*\.(?:ts\.net|local|lan|internal)\b(?::\d{1,5})?(?:/\S*)?",
    r"(?i)(?:https?://)?\b(?:localhost|[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}):\d{2,5}\b(?:/\S*)?",
    r"(?i)\blocalhost\b",
    r"(?i)\bport\s+\d{2,5}\b",
    r"(?<![\w/.])(?:~|/(?:home|etc|var|srv|opt|usr|root|run|mnt))/[^\s,;)\"']+",
]
BUILT_IN = [
    {"id": "secret", "why": "a secret, key, token, password or a path into the secret shelf", "patterns": SECRETS},
    {"id": "address", "why": "a host, address, port, path or machine name (RULES/39)", "patterns": ADDRESSES},
]


class ListError(Exception):
    pass


def home() -> str:
    env = os.environ.get("YMIR_HOME")
    if env:
        return os.path.expanduser(env)
    lib = os.path.join(ROOT, "bin", "vault", "hoard-lib.sh")
    out = subprocess.run(["bash", "-c", f'. "{lib}" >/dev/null 2>&1; r=""; ymir_home_root r; printf %s "$r"'],
                         capture_output=True, text=True, timeout=10)
    return out.stdout.strip()


def load_list(path: str) -> list[dict]:
    """The operator's entries. Anything unreadable or half-written is an error, never an empty list."""
    try:
        import yaml
        with open(path, encoding="utf-8") as fh:
            doc = yaml.safe_load(fh)
    except Exception as exc:  # noqa: BLE001 — every way of not reading it means the same thing
        raise ListError(f"the never-say list is unreadable ({type(exc).__name__})") from exc
    entries = doc.get("entries") if isinstance(doc, dict) else None
    if not isinstance(entries, list) or not entries:
        raise ListError("the never-say list has no entries")
    seen = set()
    for entry in entries:
        if not isinstance(entry, dict) or not entry.get("id") or not entry.get("why"):
            raise ListError("a never-say entry lacks an id or a why")
        ident = str(entry["id"])
        if ident in seen:
            raise ListError(f"never-say entry {ident} appears twice")
        seen.add(ident)
        if entry.get("action", "redact") not in ("redact", "hold"):
            raise ListError(f"never-say entry {ident}: action is redact or hold")
        for key in ("patterns", "literals"):
            value = entry.get(key, [])
            if not isinstance(value, list) or not all(isinstance(v, str) and v for v in value):
                raise ListError(f"never-say entry {ident}: {key} is a list of text")
        for pattern in entry.get("patterns", []):
            try:
                compiled = re.compile(pattern)
            except re.error as exc:
                raise ListError(f"never-say entry {ident}: a pattern does not compile") from exc
            if compiled.match(""):
                raise ListError(f"never-say entry {ident}: a pattern matches nothing at all")
    return entries


def machine_names(registry: str) -> list[str]:
    """Names of the DECLARED seats. A placeholder row (no tailnet name) is an ordinary word, not a machine."""
    try:
        with open(registry, encoding="utf-8") as fh:
            hosts = json.load(fh).get("hosts") or {}
    except (OSError, ValueError, AttributeError):
        return []
    names: list[str] = []
    for name, row in hosts.items():
        if isinstance(row, dict) and row.get("tailnet"):
            names += [name, str(row["tailnet"])]
    return names


def spans(text: str, entry: dict) -> list[tuple[int, int]]:
    found = []
    for pattern in entry.get("patterns", []):
        found += [m.span() for m in re.finditer(pattern, text)]
    for literal in entry.get("literals", []):
        found += [m.span() for m in re.finditer(rf"(?i)(?<!\w){re.escape(literal)}(?!\w)", text)]
    return found


def judge(text: str, entries: list[dict], names: list[str]) -> dict:
    text = text.translate(ZERO_WIDTH)
    rules = [dict(r) for r in BUILT_IN]
    if names:
        rules.append({"id": "address", "why": BUILT_IN[1]["why"], "literals": names})
    rules += entries
    hits: dict[str, dict] = {}
    cuts: list[tuple[int, int, str]] = []
    hold = False
    for rule in rules:
        found = spans(text, rule)
        if not found:
            continue
        ident = str(rule["id"])
        hits[ident] = {"id": ident, "why": " ".join(str(rule["why"]).split())}
        hold = hold or rule.get("action") == "hold"
        cuts += [(a, b, ident) for a, b in found]
    unjudged = [str(e["id"]) for e in entries if not e.get("patterns") and not e.get("literals")]
    if hold:
        return {"verdict": "hold", "text": "", "hits": list(hits.values()), "unjudged": unjudged}
    if not cuts:
        return {"verdict": "pass", "text": text, "hits": [], "unjudged": unjudged}
    out, at = [], 0
    merged: list[list] = []
    for a, b, ident in sorted(cuts):
        if merged and a < merged[-1][1]:
            merged[-1][1] = max(merged[-1][1], b)
        else:
            merged.append([a, b, ident])
    for a, b, ident in merged:
        out.append(text[at:a] + f"[withheld: {ident}]")
        at = b
    out.append(text[at:])
    return {"verdict": "redact", "text": "".join(out), "hits": list(hits.values()), "unjudged": unjudged}


def log_hits(result: dict, path: str) -> None:
    if not result["hits"]:
        return
    try:
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        with open(path, "a", encoding="utf-8") as fh:
            for hit in result["hits"]:
                fh.write(json.dumps({"at": int(time.time()), "entry": hit["id"], "verdict": result["verdict"]}) + "\n")
    except OSError as exc:
        print(f"outbound-guard: the hit was not logged: {exc}", file=sys.stderr)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="what must never leave the house")
    ap.add_argument("verb", choices=("check",))
    ap.add_argument("--text")
    ap.add_argument("--list", default=os.environ.get("SKIRNIR_NEVER_SAY", ""))
    ap.add_argument("--registry", default=os.environ.get("YMIR_FLEET_REGISTRY", ""))
    args = ap.parse_args(argv)
    text = args.text if args.text is not None else sys.stdin.read()
    base = home()
    path = args.list or os.path.join(base, "keepers", "communication", "rules", "never-say.yaml")
    try:
        entries = load_list(path)
        result = judge(text, entries, machine_names(args.registry or os.path.join(base, "hodd", "data", "fleet.json")))
    except ListError as exc:
        result = {"verdict": "hold", "text": "", "hits": [{"id": "no-list", "why": str(exc)}], "unjudged": []}
    log_hits(result, os.environ.get("SKIRNIR_GUARD_LOG") or os.path.join(base, "state", "skirnir-guard.jsonl"))
    print(json.dumps(result, ensure_ascii=False))
    if result["verdict"] == "hold":
        return 11
    if result["verdict"] == "redact":
        return 10
    return 3 if result["unjudged"] else 0


if __name__ == "__main__":
    sys.exit(main())
