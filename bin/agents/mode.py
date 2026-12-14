#!/usr/bin/env python3
"""mode.py — the library of modes: one way of working, installed into any home from the public shelf (plan 347).

  list | show <mode> | install <mode> | update [<mode>] | check [<mode>]

A copy the user has not edited is renewed by `update`; an edited one is left alone and said. A config file that
exists is the user's and is never written. Placeholders are filled from the user's own home.
Env: YMIR_HOME (or resolved by the home door) · YMIR_MODES_DIR (the shelf, for tests).  Exit: 0 ok · 1 refused · 2 usage
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SHELF = Path(os.environ.get("YMIR_MODES_DIR") or ROOT / ".agents" / "modes")
PLACEHOLDER = re.compile(r"\{([a-z_]+)\}")
KNOWN = {"operator", "heart"}


def die(msg: str, help_: str = "", code: int = 1) -> None:
    sys.stderr.write(f"error: {msg}\n" + (f"help: {help_}\n" if help_ else ""))
    raise SystemExit(code)


def home() -> Path:
    if os.environ.get("YMIR_HOME"):
        return Path(os.environ["YMIR_HOME"])
    r = subprocess.run(["bash", "-c", '. "$1" && ymir_home_root out && printf %s "$out"', "_",
                        str(ROOT / "bin" / "vault" / "hoard-lib.sh")], capture_output=True, text=True)
    if r.returncode != 0 or not r.stdout:
        die("the home did not resolve", "set YMIR_HOME")
    return Path(r.stdout)


def facts(h: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    try:
        import yaml
        doc = yaml.safe_load((h / "hodd" / "identity" / "operator.yaml").read_text(encoding="utf-8")) or {}
        who = doc.get("allfather") or {}
        if who.get("display") or who.get("name"):
            out["operator"] = str(who.get("display") or who.get("name"))
    except (OSError, ImportError):
        pass  # no operator file: the {token} stays in the copy and is reported
    try:
        heart = json.loads((h / "hodd" / "data" / "fleet.json").read_text(encoding="utf-8")).get("heart")
        if heart:
            out["heart"] = str(heart)
    except (OSError, ValueError):
        pass  # no fleet registry: the {token} stays in the copy and is reported
    return out


def meta(mode: str) -> dict[str, str]:
    block = (SHELF / mode / "MODE.md").read_text(encoding="utf-8").split("---", 2)
    if len(block) < 3:
        return {}
    pairs = (l.split(":", 1) for l in block[1].splitlines() if ":" in l)
    return {k.strip(): v.strip() for k, v in pairs}


def modes() -> list[str]:
    return sorted(p.parent.name for p in SHELF.glob("*/MODE.md"))


def pick(name: str | None) -> list[str]:
    if name is None:
        return modes()
    if name not in modes():
        die(f"no mode named {name}", "mode.sh list")
    return [name]


def files(mode: str, h: Path) -> list[tuple[Path, Path, bool]]:
    """(shipped, installed, is_config) for every file a mode puts in the home."""
    out = [(SHELF / mode / "runbook.md", h / "hodd" / "docs" / "runbooks" / f"{mode}.md", False)]
    for ex in sorted((SHELF / mode / "config").glob("*.example")):
        out.append((ex, h / "config" / ex.name[: -len(".example")], True))
    for tpl in sorted((SHELF / mode / "templates").glob("*")):
        out.append((tpl, h / "hodd" / "docs" / "runbooks" / f"{mode}-templates" / tpl.name, False))
    return out


def digest(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def record(h: Path) -> dict:
    try:
        return json.loads((h / "config" / "modes.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}  # nothing installed yet


def install(mode: str, h: Path, rec: dict) -> None:
    known = facts(h)
    mine = rec.setdefault(mode, {})
    for src, dst, is_config in files(mode, h):
        text = PLACEHOLDER.sub(lambda m: known.get(m.group(1), m.group(0)), src.read_text(encoding="utf-8"))
        rel = str(dst.relative_to(h))
        if dst.exists():
            now = dst.read_text(encoding="utf-8")
            if now == text:
                mine[rel] = digest(text)
                continue
            if is_config or digest(now) != mine.get(rel):
                print(f"kept    {rel} — {'your config' if is_config else 'you edited it'}; the shipped one is {src}")
                continue
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_text(text, encoding="utf-8")
        mine[rel] = digest(text)
        print(f"wrote   {rel}")
        left = sorted(set(PLACEHOLDER.findall(text)) & KNOWN)
        if left:
            print(f"unfilled {rel}: {', '.join(left)} — your home does not say it yet")


def check(mode: str, h: Path | None, rec: dict) -> list[str]:
    bad: list[str] = []
    d = SHELF / mode
    m = meta(mode)
    if m.get("name") != mode:
        bad.append(f"{mode}: MODE.md name is not the folder name")
    if not m.get("description"):
        bad.append(f"{mode}: no description")
    if not (d / "runbook.md").is_file():
        bad.append(f"{mode}: no runbook.md")
    else:
        odd = set(PLACEHOLDER.findall((d / "runbook.md").read_text(encoding="utf-8"))) - KNOWN
        if odd:
            bad.append(f"{mode}: unknown placeholder {', '.join(sorted(odd))}")
    for door in filter(None, (x.strip() for x in m.get("doors", "").split(","))):
        if not (ROOT / door).is_file():
            bad.append(f"{mode}: door {door} does not exist")
    if h is not None:
        for rel in rec.get(mode, {}):
            if not (h / rel).is_file():
                bad.append(f"{mode}: installed file is gone: {rel}")
    return bad


def main(argv: list[str]) -> None:
    if argv[:1] in (["-h"], ["--help"]):
        print(__doc__)
        return
    verb = argv[0] if argv else "list"
    name = argv[1] if len(argv) > 1 else None
    if verb == "list":
        for mode in modes():
            print(f"{mode}\t{meta(mode).get('description', '')}")
        return
    if verb in ("show", "install") and name is None:
        die(f"{verb} needs a mode", "mode.sh list", 2)
    if verb == "show":
        print((SHELF / pick(name)[0] / "MODE.md").read_text(encoding="utf-8"))
        return
    if verb == "check":
        h = home() if name or os.environ.get("YMIR_HOME") else None
        rec = record(h) if h else {}
        bad = [b for mode in pick(name) for b in check(mode, h, rec)]
        for b in bad:
            print(f"red     {b}")
        print(f"checked {len(pick(name))} mode(s): {'ok' if not bad else f'{len(bad)} fault(s)'}")
        raise SystemExit(1 if bad else 0)
    if verb not in ("install", "update"):
        die(f"unknown action {verb}", "mode.sh list|show|install|update|check", 2)
    h = home()
    rec = record(h)
    wanted = pick(name) if name else [m for m in modes() if m in rec]
    for mode in wanted:
        install(mode, h, rec)
    if wanted:
        (h / "config").mkdir(parents=True, exist_ok=True)
        (h / "config" / "modes.json").write_text(json.dumps(rec, indent=2, sort_keys=True) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main(sys.argv[1:])
