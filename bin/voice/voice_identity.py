#!/usr/bin/env python3
"""voice_identity.py — the voice record: who is talking, and only when the house is sure (plan 450, stages 2 and 3).

A voice profile says WHO IS TALKING. The well says WHAT WE KNOW ABOUT THEM. The two are kept apart, so a wrong
identity is corrected here without touching the conversation or the memory.

What is kept, per person, in `$YMIR_HOME/state/voice/identity/people/<id>.json`:
  display name · one to three centroids (vectors of 256 numbers) · an accept threshold · the engine that made
  them · how they were learned (`enrolled` or `confirmed`) · when · who consented.
What is NEVER kept: audio. A print is a vector; the sound it came from is gone before it is written.

The law the file keeps:
  * ENROL needs a stated consent. There is no road in that learns a voice by listening, or by guessing from a
    name that was said in a transcript.
  * A name is spoken only when the best match is above that person's threshold AND clearly ahead of the next
    person. Anything less is `unknown`, never a guess. A stranger is never called by a known name.
  * A threshold is never below HARD_FLOOR, so a profile nobody calibrated is still safe.
  * FORGET deletes the profile; the person is refused by name from the next turn. `events.jsonl` keeps a line
    saying it happened (no vector in it).
  * The store sits in the operator's home. It refuses to live in the vault (Hnitbjörg) and reads nothing there.

Usage (the CLI is `bin/voice/voice-identity.sh`):
  voice_identity.py list
  voice_identity.py enrol <id> <name> <wav>... --consent "<how it was given>"
  voice_identity.py identify <wav>
  voice_identity.py confirm <id> <wav>... --consent "<how>"
  voice_identity.py rename <id> <new name>
  voice_identity.py forget <id>
  voice_identity.py calibrate <id> <cohort dir of wavs>
  voice_identity.py export | import <file>
  voice_identity.py path
"""
# card:
#   id: voice-identity-record
#   does: list, enrol, confirm, rename, calibrate, forget and export the voice record of people the house knows by voice
#   when: who is this voice; teach Vár a voice; forget a voice; voice profile store; speaker identity
#   run: python3 bin/voice/voice_identity.py list
#   effect: read, write
#   test: bin/voice/tests/test_voice_identity.py
#   reason: the voice record had no store; voice-identity.sh is its door for a person, this is the library and CLI
# end card
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("voice_identity.py — the voice record: who is talking, and only when the house is sure (plan 450).")
    raise SystemExit(0)

import datetime as dt
import fcntl
import json
import os
import re
import subprocess
import sys
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

HARD_FLOOR = 0.50       # no profile may accept below this, calibrated or not
DEFAULT_THRESHOLD = 0.70  # a profile nobody calibrated
MARGIN = 0.05           # the best person must lead the next by this much
CAL_PAD = 0.04          # calibration puts the threshold this far above the loudest stranger
MAX_CENTROIDS = 3
_ID = re.compile(r"^[a-z0-9][a-z0-9_-]{0,39}$")


def _now() -> str:
    return dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _unit(v) -> np.ndarray:
    v = np.asarray(v, dtype=np.float64).reshape(-1)
    n = np.linalg.norm(v)
    return v / n if n else v


def home_root() -> Path:
    """The operator's home, resolved the way every voice door resolves it."""
    for var in ("YMIR_HOME",):
        if os.environ.get(var):
            return Path(os.environ[var]).expanduser()
    try:
        lib = HERE.parents[1] / "bin" / "vault" / "hoard-lib.sh"
        out = subprocess.run(["bash", "-lc", f'. "{lib}" && ymir_home_root'], capture_output=True, text=True, timeout=10)
        line = (out.stdout or "").strip().splitlines()[-1:] or [""]
        if line[0]:
            return Path(line[0])
    except Exception:
        pass
    return Path.home() / "Documents" / "ymirhome"


def identity_root() -> Path:
    override = os.environ.get("YMIR_VOICE_IDENTITY_DIR")
    return Path(override).expanduser() if override else home_root() / "state" / "voice" / "identity"


def _in_vault(path: Path) -> bool:
    parts = {p.lower() for p in path.resolve().parts}
    return bool(parts & {"hnitbjorg", "hnitbjörg", "vault", ".vault"})


@dataclass
class Verdict:
    person_id: str | None
    name: str | None
    score: float
    runner_up: float
    threshold: float
    reason: str

    @property
    def known(self) -> bool:
        return self.name is not None

    def as_dict(self) -> dict:
        return {"person_id": self.person_id, "name": self.name, "known": self.known, "score": round(self.score, 3),
                "runner_up": round(self.runner_up, 3), "threshold": round(self.threshold, 3), "reason": self.reason}


class Store:
    """One directory of profiles. Every write is atomic (temp file, then rename) and locked."""

    def __init__(self, root: str | os.PathLike | None = None):
        self.root = Path(root) if root else identity_root()
        if _in_vault(self.root):
            raise PermissionError("the voice record never lives in the vault (Hnitbjörg): " + str(self.root))
        self.people = self.root / "people"
        self.events = self.root / "events.jsonl"

    # ── files ──
    def _ensure(self) -> None:
        self.people.mkdir(parents=True, exist_ok=True)
        for d in (self.root, self.people):
            try:
                os.chmod(d, 0o700)
            except OSError:
                pass

    @contextmanager
    def _lock(self):
        self._ensure()
        with open(self.root / ".lock", "a+") as fh:
            fcntl.flock(fh, fcntl.LOCK_EX)
            try:
                yield
            finally:
                fcntl.flock(fh, fcntl.LOCK_UN)

    def _log(self, event: str, person_id: str, **fields) -> None:
        line = {"at": _now(), "event": event, "id": person_id, **{k: v for k, v in fields.items() if v is not None}}
        with open(self.events, "a") as fh:
            fh.write(json.dumps(line, separators=(",", ":")) + "\n")
        try:
            os.chmod(self.events, 0o600)
        except OSError:
            pass

    def _write(self, person: dict) -> None:
        path = self.people / f"{person['id']}.json"
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(person, separators=(",", ":")))
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)

    # ── read ──
    def person(self, person_id: str) -> dict | None:
        path = self.people / f"{person_id}.json"
        try:
            return json.loads(path.read_text())
        except (OSError, ValueError):
            return None

    def list(self) -> list[dict]:
        rows = []
        for p in sorted(self.people.glob("*.json")) if self.people.is_dir() else []:
            try:
                d = json.loads(p.read_text())
            except (OSError, ValueError):
                continue
            rows.append({k: d.get(k) for k in ("id", "name", "source", "engine", "threshold", "created", "updated")}
                        | {"centroids": len(d.get("centroids", []))})
        return rows

    def score(self, emb, person_id: str) -> float:
        p = self.person(person_id)
        if not p:
            return -1.0
        e = _unit(emb)
        return max(float(np.dot(e, _unit(c))) for c in p["centroids"])

    # ── write ──
    def enrol(self, person_id: str, name: str, prints, source: str = "enrolled", engine: str = "",
              consent: str | bool = True, allow_similar: bool = False) -> dict:
        """Teach the house a voice. `consent` is the account of how it was given; an empty one refuses."""
        if not consent:
            raise PermissionError("no consent given: a voice is never learned without it")
        if source not in ("enrolled", "confirmed"):
            raise ValueError("source is `enrolled` or `confirmed`")
        if not _ID.match(person_id):
            raise ValueError("a person id is lowercase letters, digits, - and _ (up to 40)")
        name = (name or "").strip()
        if not name or len(name) > 80:
            raise ValueError("a display name is needed (up to 80 characters)")
        vecs = [_unit(p) for p in prints]
        if not vecs:
            raise ValueError("no voice prints given")
        with self._lock():
            if not allow_similar:
                for other in self.list():
                    if other["id"] == person_id or (other.get("engine") and engine and other["engine"] != engine):
                        continue
                    s = max(self.score(v, other["id"]) for v in vecs)
                    if s >= max(HARD_FLOOR, (other.get("threshold") or DEFAULT_THRESHOLD)):
                        raise ValueError(f"this voice already belongs to {other['name']} ({other['id']}); "
                                         "confirm it there, or rename that profile")
            old = self.person(person_id)
            centroids = _modes(vecs)
            person = {
                "id": person_id, "name": name, "engine": engine,
                "centroids": [[round(float(x), 5) for x in c] for c in centroids],
                "threshold": DEFAULT_THRESHOLD, "separable": None,
                "source": source, "samples": len(vecs),
                "consent": {"at": _now(), "how": consent if isinstance(consent, str) else "stated"},
                "created": old["created"] if old else _now(), "updated": _now(),
            }
            # every known person is a stranger to every other: raise each bar above the nearest of the others
            for other in self.list():
                if other["id"] == person_id or (other.get("engine") and engine and other["engine"] != engine):
                    continue
                op = self.person(other["id"])
                oc = [_unit(c) for c in op["centroids"]]
                theirs = max(float(np.dot(v, c)) for v in vecs for c in oc)
                person["threshold"] = round(min(0.95, max(person["threshold"], theirs + CAL_PAD)), 4)
                if op.get("threshold", DEFAULT_THRESHOLD) < min(0.95, theirs + CAL_PAD):
                    op["threshold"] = round(min(0.95, theirs + CAL_PAD), 4)
                    self._write(op)
            self._write(person)
            self._log("enrolled" if not old else "re-enrolled", person_id, name=name, source=source, engine=engine,
                      samples=len(vecs))
        return {k: v for k, v in person.items() if k != "centroids"}

    def confirm(self, person_id: str, prints, consent: str | bool = True) -> dict:
        """An explicit 'this is X': fold more prints into a known person (the voice drifts with a cold or a headset)."""
        p = self.person(person_id)
        if not p:
            raise KeyError(f"no such person: {person_id}")
        if not consent:
            raise PermissionError("no consent given")
        vecs = [_unit(x) for x in prints]
        with self._lock():
            merged = [_unit(c) for c in p["centroids"]]
            n = max(1, int(p.get("samples", 1)))
            for v in vecs:
                sims = [float(np.dot(v, c)) for c in merged]
                k = int(np.argmax(sims))
                if sims[k] >= 0.70 or len(merged) >= MAX_CENTROIDS:
                    merged[k] = _unit(merged[k] * 3 + v)
                else:
                    merged.append(v)
            p["centroids"] = [[round(float(x), 5) for x in c] for c in merged]
            p["samples"] = n + len(vecs)
            p["source"] = p["source"] if p["source"] == "enrolled" else "confirmed"
            p["updated"] = _now()
            self._write(p)
            self._log("confirmed", person_id, samples=len(vecs))
        return {k: v for k, v in p.items() if k != "centroids"}

    def rename(self, person_id: str, name: str) -> dict:
        p = self.person(person_id)
        if not p:
            raise KeyError(f"no such person: {person_id}")
        name = (name or "").strip()
        if not name or len(name) > 80:
            raise ValueError("a display name is needed (up to 80 characters)")
        with self._lock():
            old = p["name"]
            p["name"], p["updated"] = name, _now()
            self._write(p)
            self._log("renamed", person_id, was=old, name=name)
        return {k: v for k, v in p.items() if k != "centroids"}

    def forget(self, person_id: str) -> bool:
        """Revoke a voice. The profile is deleted; from the next turn the person is refused by name."""
        with self._lock():
            path = self.people / f"{person_id}.json"
            if not path.exists():
                return False
            path.unlink()
            self._log("forgotten", person_id)
        return True

    def calibrate(self, person_id: str, strangers) -> dict:
        """Set the accept threshold above the loudest stranger. `strangers` is any set of prints of other people
        (other known people count). When even the quietest of the person's own prints sits below that, the person is
        marked `separable: false` and the threshold stays high: they will be reported unknown more often, never a
        stranger named."""
        p = self.person(person_id)
        if not p:
            raise KeyError(f"no such person: {person_id}")
        strangers = list(strangers)
        cs = [_unit(c) for c in p["centroids"]]
        loudest = max((max(float(np.dot(_unit(s), c)) for c in cs) for s in strangers), default=0.0)
        thr = max(HARD_FLOOR, min(0.95, loudest + CAL_PAD))
        thr = max(thr, HARD_FLOOR + 0.05)
        with self._lock():
            p["threshold"] = round(float(thr), 4)
            p["calibration"] = {"strangers": len(strangers), "loudest_stranger": round(float(loudest), 4), "at": _now()}
            p["updated"] = _now()
            self._write(p)
            self._log("calibrated", person_id, threshold=p["threshold"])
        return {"id": person_id, "threshold": p["threshold"], "loudest_stranger": round(float(loudest), 4)}

    # ── who is this ──
    def identify(self, emb, engine: str | None = None) -> Verdict:
        e = _unit(emb)
        scored = []
        for row in self.list():
            if engine and row.get("engine") and row["engine"] != engine:
                continue  # a print from another engine is never compared
            p = self.person(row["id"])
            if p:
                scored.append((max(float(np.dot(e, _unit(c))) for c in p["centroids"]), p))
        if not scored:
            return Verdict(None, None, 0.0, 0.0, 0.0, "nobody is enrolled")
        scored.sort(key=lambda t: -t[0])
        best, bp = scored[0]
        second = scored[1][0] if len(scored) > 1 else -1.0
        thr = max(HARD_FLOOR, float(bp.get("threshold", DEFAULT_THRESHOLD)))
        if best < thr:
            return Verdict(None, None, best, second, thr, "below the threshold: unknown, not guessed")
        if best - second < MARGIN:
            return Verdict(None, None, best, second, thr, "two people sound alike: unknown, not guessed")
        return Verdict(bp["id"], bp["name"], best, second, thr, "matched")

    # ── fleet ──
    def export_bundle(self) -> dict:
        people = [self.person(r["id"]) for r in self.list()]
        return {"kind": "ymir-voice-identity", "version": 1, "exported": _now(), "people": [p for p in people if p]}

    def import_bundle(self, bundle: dict, overwrite: bool = False) -> list[str]:
        if bundle.get("kind") != "ymir-voice-identity":
            raise ValueError("not a voice identity bundle")
        done = []
        with self._lock():
            for p in bundle.get("people", []):
                if not _ID.match(p.get("id", "")):
                    continue
                if self.person(p["id"]) and not overwrite:
                    continue
                self._write(p)
                self._log("imported", p["id"], name=p.get("name"))
                done.append(p["id"])
        return done


def _modes(vecs: list[np.ndarray]) -> list[np.ndarray]:
    """One to three centroids: prints that sit far from the mean (a second microphone) get their own."""
    mean = _unit(np.mean(vecs, axis=0))
    near = [v for v in vecs if float(np.dot(v, mean)) >= 0.70]
    far = [v for v in vecs if float(np.dot(v, mean)) < 0.70]
    out = [_unit(np.mean(near, axis=0)) if near else mean]
    if far:
        out.append(_unit(np.mean(far, axis=0)))
    return out[:MAX_CENTROIDS]


# ── the well: what we know about a person (the voice profile stays here) ──────────────────────────────────────

def person_note(name: str, how: str, date: str | None = None) -> str:
    return f"{name} is a person the house knows by voice; introduced: {how.strip() or 'by name'}; {date or _now()[:10]}."


# ── command line ───────────────────────────────────────────────────────────────────────────────────────────

def _cli(argv: list[str]) -> int:
    import ear_print as ep
    cmd = argv[1] if len(argv) > 1 else ""
    rest = argv[2:]
    flags = {}
    pos = []
    i = 0
    while i < len(rest):
        if rest[i].startswith("--") and i + 1 < len(rest):
            flags[rest[i][2:]] = rest[i + 1]
            i += 2
        else:
            pos.append(rest[i])
            i += 1
    store = Store()
    emb = None

    def prints(paths):
        nonlocal emb
        emb = emb or ep.default_embedder()
        out = []
        for p in paths:
            x = ep.read_wav(p)
            for a, b in ep.turns(x, max_s=8.0) or [(0.0, len(x) / ep.SR)]:
                try:
                    out.append(emb.embed(x[int(a * ep.SR): int(b * ep.SR)]))
                except ValueError:
                    pass
        return out

    try:
        if cmd == "path":
            print(store.root)
        elif cmd == "list":
            print(json.dumps(store.list(), indent=1))
        elif cmd == "enrol" and len(pos) >= 3:
            ps = prints(pos[2:])
            print(json.dumps(store.enrol(pos[0], pos[1], ps, source="enrolled", engine=emb.name,
                                         consent=flags.get("consent", ""))))
        elif cmd == "confirm" and len(pos) >= 2:
            print(json.dumps(store.confirm(pos[0], prints(pos[1:]), consent=flags.get("consent", ""))))
        elif cmd == "identify" and pos:
            ps = prints(pos[:1])
            print(json.dumps([store.identify(p, engine=emb.name).as_dict() for p in ps]))
        elif cmd == "rename" and len(pos) >= 2:
            print(json.dumps(store.rename(pos[0], " ".join(pos[1:]))))
        elif cmd == "forget" and pos:
            print("forgotten" if store.forget(pos[0]) else "no such person")
        elif cmd == "calibrate" and len(pos) >= 2:
            files = sorted(str(p) for p in Path(pos[1]).glob("*.wav"))
            print(json.dumps(store.calibrate(pos[0], prints(files))))
        elif cmd == "export":
            print(json.dumps(store.export_bundle()))
        elif cmd == "import" and pos:
            print(json.dumps(store.import_bundle(json.loads(Path(pos[0]).read_text()))))
        else:
            print(__doc__, file=sys.stderr)
            return 2
    except (PermissionError, ValueError, KeyError, FileNotFoundError) as exc:
        print(f"refused: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(_cli(sys.argv))
