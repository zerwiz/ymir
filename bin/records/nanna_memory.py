#!/usr/bin/env python3
"""Nanna's own memory: what the voice has learned, kept by her and correctable by hand.

The truth is an append-only log, `$YMIR_HOME/hodd/memory/rodd/memories.jsonl`, which travels with the home.
`nanna-memory.db` beside it is a SQLite full-text index rebuilt from the log on each machine and never
tracked: a binary store shared through git has been merged into a malformed file before.

A correction or a forgetting is a new line, never a rewrite. The store holds no secret: a write that looks
like one is refused. It reads only its own log, and at seeding the memory sheet and the voice's own episodes
in the well. It opens nothing on the secrets shelf and nothing in the vault.

  nanna-memory.sh list [--kind K] [--limit N]
  nanna-memory.sh add <text> [--kind K] [--tags a,b] [--salience 0..1] [--source S]
  nanna-memory.sh search <words> [--kind K] [--limit N]
  nanna-memory.sh correct <id> <new text>
  nanna-memory.sh forget <id>
  nanna-memory.sh seed

Kinds: lesson, fact, preference, person, machine. Exit: 0 done · 1 refused or failed · 2 usage.
"""
from __future__ import annotations

import argparse
import datetime as dt
import fcntl
import hashlib
import json
import os
import re
import sqlite3
import subprocess
import sys
from contextlib import contextmanager
from pathlib import Path

KINDS = ("lesson", "fact", "preference", "person", "machine")
ROOT = Path(__file__).resolve().parents[2]

SECRET_SHAPES = tuple(re.compile(p, re.I) for p in (
    r"-----BEGIN [A-Z ]*PRIVATE KEY",
    r"\b(sk|rk|pk)-[A-Za-z0-9_-]{16,}",
    r"\bgh[pousr]_[A-Za-z0-9]{20,}",
    r"\bgithub_pat_[A-Za-z0-9_]{20,}",
    r"\bxox[abprs]-[A-Za-z0-9-]{10,}",
    r"\bAKIA[0-9A-Z]{16}\b",
    r"\bAIza[0-9A-Za-z_-]{30,}",
    r"\bAGE-SECRET-KEY-1[0-9A-Z]{20,}",
    r"\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}",
    r"\b\d{8,10}:[A-Za-z0-9_-]{35}\b",
    r"\b(password|passwd|passphrase|secret|token|api[_ -]?key|pin code)\b\s*(is|=|:)\s*\S{4,}",
))


class Refused(ValueError):
    pass


def looks_secret(text: str) -> bool:
    return any(p.search(text) for p in SECRET_SHAPES)


def home() -> Path:
    named = os.environ.get("YMIR_HOME")
    if not named:
        lib = ROOT / "bin" / "vault" / "hoard-lib.sh"
        out = subprocess.run(["bash", "-c", '. "$1" >/dev/null 2>&1; ymir_home_root YMIR_HOME >/dev/null 2>&1; printf %s "$YMIR_HOME"',
                              "_", str(lib)], capture_output=True, text=True, timeout=30)
        named = out.stdout.strip()
    if not named or not Path(named).is_dir():
        raise Refused("the home did not resolve, so nothing was read or written")
    return Path(named)


def _now() -> str:
    return dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


class Store:
    def __init__(self, base: Path | None = None, state_dir: Path | None = None):
        self.base = base or (home() / "hodd" / "memory" / "rodd")
        self.log = self.base / "memories.jsonl"
        self.db = self.base / "nanna-memory.db"
        # Runtime lock lives on the state shelf, never in the record (plan 442, P-0152).
        if state_dir is None:
            env_state = os.environ.get("YMIR_STATE_DIR")
            env_home = os.environ.get("YMIR_HOME")
            if env_state:
                state_dir = Path(env_state)
            elif env_home:
                state_dir = Path(env_home) / "state"
            elif self.base.parent.name == "memory":
                state_dir = self.base.parents[2] / "state"
            else:
                state_dir = self.base / ".state"
        self.lock = Path(state_dir) / "nanna-memory" / "rodd.lock"

    # ── the log ──────────────────────────────────────────────────────────────
    def _ready(self) -> None:
        self.base.mkdir(parents=True, exist_ok=True)
        ignore = self.base / ".gitignore"
        if not ignore.exists():
            ignore.write_text("# the index is per machine; memories.jsonl is the truth\nnanna-memory.db*\n", encoding="utf-8")

    @contextmanager
    def _locked(self):
        self._ready()
        self.lock.parent.mkdir(parents=True, exist_ok=True)
        with open(self.lock, "w", encoding="utf-8") as fh:
            fcntl.flock(fh, fcntl.LOCK_EX)
            yield

    def _append(self, row: dict) -> None:
        with open(self.log, "a", encoding="utf-8") as fh:
            fh.write(json.dumps(row, ensure_ascii=False) + "\n")

    def rows(self) -> dict[str, dict]:
        """The memories as they stand: every line of the log replayed, newest word winning."""
        out: dict[str, dict] = {}
        if not self.log.exists():
            return out
        for raw in self.log.read_text(encoding="utf-8", errors="replace").splitlines():
            try:
                row = json.loads(raw)
                key, op = row["id"], row.get("op", "add")
            except (ValueError, KeyError, TypeError):
                continue   # a torn or conflicted line loses itself, never the store
            if op == "add":
                out[key] = row
            elif op == "correct" and key in out:
                out[key] = {**out[key], "text": row.get("text", out[key]["text"]), "corrected": row.get("when")}
            elif op == "forget":
                out.pop(key, None)
        return out

    # ── the index ────────────────────────────────────────────────────────────
    def _index(self) -> sqlite3.Connection:
        self._ready()
        stamp = hashlib.sha256(self.log.read_bytes() if self.log.exists() else b"").hexdigest()
        con = sqlite3.connect(self.db, timeout=10)
        con.execute("CREATE TABLE IF NOT EXISTS meta(stamp TEXT)")
        had = con.execute("SELECT stamp FROM meta").fetchone()
        if had and had[0] == stamp:
            return con
        with con:
            con.execute("DROP TABLE IF EXISTS memory")
            con.execute("CREATE VIRTUAL TABLE memory USING fts5(id UNINDEXED, at UNINDEXED, kind UNINDEXED, text, "
                        "tags, salience UNINDEXED, source UNINDEXED, tokenize='porter unicode61 remove_diacritics 2')")
            con.executemany("INSERT INTO memory VALUES(?,?,?,?,?,?,?)", [
                (r["id"], r.get("when", ""), r.get("kind", "fact"), r.get("text", ""), " ".join(r.get("tags") or []),
                 r.get("salience", 0.5), r.get("source", "")) for r in self.rows().values()])
            con.execute("DELETE FROM meta")
            con.execute("INSERT INTO meta VALUES(?)", (stamp,))
        return con

    # ── the doors ────────────────────────────────────────────────────────────
    @staticmethod
    def _clean(text: str) -> str:
        text = " ".join(str(text or "").split())
        if not text:
            raise Refused("there is nothing to remember")
        if len(text) > 2000:
            raise Refused("a memory is a few sentences, at most 2000 characters")
        if looks_secret(text):
            raise Refused("that looks like a secret, so it was not kept")
        return text

    def remember(self, text: str, kind: str = "fact", tags=None, salience: float = 0.5,
                 source: str = "nanna", when: str | None = None) -> tuple[dict, bool]:
        """Keep one memory. Returns (row, new); the same words twice are kept once."""
        text = self._clean(text)
        kind = (kind or "fact").strip().lower()
        if kind not in KINDS:
            raise Refused(f"kind is one of {', '.join(KINDS)}")
        if isinstance(tags, str):
            tags = tags.split(",")
        tags = [t.strip().lower() for t in (tags or []) if str(t).strip()]
        if looks_secret(" ".join(tags)):
            raise Refused("a tag looks like a secret, so nothing was kept")
        key = hashlib.sha256(text.lower().encode()).hexdigest()[:12]
        with self._locked():
            had = self.rows().get(key)
            if had:
                return had, False
            row = {"op": "add", "id": key, "when": when or _now(), "kind": kind, "text": text, "tags": tags,
                   "salience": min(1.0, max(0.0, float(salience))), "source": source}
            self._append(row)
        return row, True

    def correct(self, key: str, text: str) -> None:
        text = self._clean(text)
        with self._locked():
            if key not in self.rows():
                raise Refused(f"no memory has the id {key}")
            self._append({"op": "correct", "id": key, "when": _now(), "text": text})

    def forget(self, key: str) -> None:
        with self._locked():
            if key not in self.rows():
                raise Refused(f"no memory has the id {key}")
            self._append({"op": "forget", "id": key, "when": _now()})

    def recall(self, query: str = "", kind: str = "", limit: int = 8) -> list[dict]:
        """Full-text matches, best first; with no words, the newest."""
        limit = min(50, max(1, int(limit or 8)))
        words = re.findall(r"\w{2,}", query or "", re.UNICODE)
        if (query or "").strip() and not words:
            return []
        where, args = [], []
        if words:
            where.append("memory MATCH ?")
            args.append(" OR ".join(f'"{w}"' for w in words))
        if kind:
            where.append("kind = ?")
            args.append(kind.strip().lower())
        order = "bm25(memory), salience DESC" if words else "at DESC"
        with self._locked():
            con = self._index()
        try:
            cur = con.execute("SELECT id, at, kind, text, tags, salience, source FROM memory "
                              + (f"WHERE {' AND '.join(where)} " if where else "") + f"ORDER BY {order} LIMIT ?",
                              (*args, limit))
            return [dict(zip(("id", "when", "kind", "text", "tags", "salience", "source"), r)) for r in cur]
        finally:
            con.close()


# ── seeding ──────────────────────────────────────────────────────────────────
SHEET_LINE = re.compile(r"^- (\d{4}-\d{2}-\d{2}) · (\w+) · (.*)$")


def sheet_memories(path: Path):
    """`- date · kind · memory`, with indented continuation lines."""
    entry = None
    for line in (path.read_text(encoding="utf-8").splitlines() if path.is_file() else []) + [""]:
        match = SHEET_LINE.match(line)
        if entry and not match and line.startswith("  ") and line.strip():
            entry[2] += " " + line.strip()
            continue
        if entry:
            yield entry
        entry = [match[1], match[2], match[3]] if match else None
        if line.startswith("## CHANGE LOG"):
            return


def well_memories(path: Path):
    """The voice's own episodes: what Nanna asked the well to keep."""
    for raw in (path.read_text(encoding="utf-8", errors="replace").splitlines() if path.is_file() else []):
        try:
            row = json.loads(raw)
        except ValueError:
            continue
        if isinstance(row, dict) and row.get("source") == "voice" and str(row.get("quarantined")) != "True":
            yield row


def seed(store: Store, root: Path) -> tuple[int, int]:
    kept = refused = 0
    found = [(text, kind if kind in KINDS else "fact", f"{day}T00:00:00Z", "sheet", 0.7)
             for day, kind, text in sheet_memories(root / "hodd" / "memory" / "rodd" / "NANNA-MEMORY.md")]
    found += [(r.get("content", ""), "lesson", str(r.get("timestamp", ""))[:19] + "Z", "well", r.get("salience", 0.5))
              for r in well_memories(root / "hodd" / "memory" / "well" / "episodes.jsonl")]
    for text, kind, when, source, salience in found:
        try:
            _, new = store.remember(text, kind, [], float(salience), source, when)
            kept += new
        except (Refused, TypeError) as err:
            refused += 1
            print(f"not kept ({source}): {err}", file=sys.stderr)
    return kept, refused


def line(row: dict) -> str:
    return f"{row['id']} · {str(row.get('when', ''))[:10]} · {row.get('kind')} · {row.get('text')}"


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="nanna-memory.sh", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="verb", required=True)
    p = sub.add_parser("list")
    p.add_argument("--kind", default="", choices=("", *KINDS))
    p.add_argument("--limit", type=int, default=50)
    p = sub.add_parser("add")
    p.add_argument("text")
    p.add_argument("--kind", default="fact", choices=KINDS)
    p.add_argument("--tags", default="")
    p.add_argument("--salience", type=float, default=0.5)
    p.add_argument("--source", default="hand")
    p = sub.add_parser("search")
    p.add_argument("words", nargs="+")
    p.add_argument("--kind", default="", choices=("", *KINDS))
    p.add_argument("--limit", type=int, default=8)
    p = sub.add_parser("correct")
    p.add_argument("id")
    p.add_argument("text")
    sub.add_parser("forget").add_argument("id")
    sub.add_parser("seed")
    a = ap.parse_args(argv)
    try:
        store = Store()
        if a.verb in ("list", "search"):
            rows = store.recall(" ".join(getattr(a, "words", [])), a.kind, a.limit)
            print("\n".join(line(r) for r in rows) if rows else "nothing remembered matches")
        elif a.verb == "add":
            row, new = store.remember(a.text, a.kind, a.tags, a.salience, a.source)
            print(("kept " if new else "already kept ") + line(row))
        elif a.verb == "correct":
            store.correct(a.id, a.text)
            print(f"corrected {a.id}")
        elif a.verb == "forget":
            store.forget(a.id)
            print(f"forgot {a.id} (the log keeps the line; no door returns it)")
        elif a.verb == "seed":
            kept, refused = seed(store, home())
            print(f"seeded {kept} new memories, {refused} refused")
    except (Refused, OSError, sqlite3.Error) as err:
        print(f"nanna-memory: {err}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
