#!/usr/bin/env python3
"""meeting_ear.py — the meeting ear: listen to everyone, say who said it, and answer the right person (plan 450, stage 4).

A Meeting takes sound in, a stretch at a time, and keeps:

  * the turns, each with a speaker label (a person's name when the voice record knows them and is sure, else
    `Speaker N`), a start and an end, and the words once a transcriber has heard them;
  * the last N turns of each speaker and a short room summary, so a reply is built from the right person's own
    words;
  * an outbox: what Vár was asked to say to whom, and how (aloud to the room, or privately).

It writes no audio and no voice print. The record it can save (`save`) holds labels, times and words only. Anonymous
`Speaker N` clusters live in memory and die with the meeting; a named person comes from the voice record, which is
the one place a voice is kept (voice_identity.py).

Addressing: `parse_directive("Vár, tell Ada the report is ready")` returns who it is for and what to say.
"Vár, what did Bram say?" is a question about the meeting, answered from the transcript.

Usage:
  meeting_ear.py run <wav> [--title T] [--stt]     diarise a recording into a labelled transcript
  meeting_ear.py parse "<sentence>"                what a spoken line asks of Vár, as JSON
"""
# card:
#   id: meeting-ear
#   does: diarise a recording into a labelled transcript and parse a spoken line that addresses a person by name
#   when: who said what in a meeting; tell <name>; address a speaker; meeting transcript with speakers
#   run: python3 bin/voice/meeting_ear.py parse "Vár, tell Ada hello"
#   effect: read
#   test: bin/voice/tests/test_voice_identity.py
#   reason: snotra-the-meeting-ear transcribes a call without speaker labels; this labels and addresses
# end card
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("meeting_ear.py — the meeting ear: listen to everyone, say who said it, and answer the right person (plan 450).")
    raise SystemExit(0)

import datetime as dt
import json
import os
import re
import sys
import time
from collections import deque
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import ear_print as ep  # noqa: E402
import voice_identity as vi  # noqa: E402

SR = ep.SR


def wake_names() -> list[str]:
    """The names the voice answers to (the house's own word, never a hard-coded one): YMIR_VOICE_WAKE_NAMES."""
    raw = os.environ.get("YMIR_VOICE_WAKE_NAMES", "vár,var,nanna")
    return [w.strip().lower() for w in raw.split(",") if w.strip()]


# ── addressing ──────────────────────────────────────────────────────────────────────────────────────────────

_PRIVATE = re.compile(r"\b(privately|in private|quietly|discreetly|just to|only to|whisper(?:ed)?(?: to)?)\b", re.I)
_TELL = re.compile(r"^(?P<verb>(?i:tell|answer|reply to|respond to|say to|ask|let|remind|inform|message|text))\s+"
                   r"(?P<who>[A-Za-zÀ-ÖØ-öø-ÿ'’.-]+(?:\s+[A-ZÀ-Ö][A-Za-zÀ-ÖØ-öø-ÿ'’.-]+)?)"
                   r"(?P<rest>.*)$", re.S)
_RECALL = re.compile(r"^(?:what|when|where|why|how|did|does)\b.*?\b(?:did|does|has|have|was|is|were)?\s*"
                     r"(?P<who>[A-Z][A-Za-zÀ-ÖØ-öø-ÿ'’.-]+)\s+(?:say|said|ask(?:ed)?|mean|meant|want(?:ed)?|think|thought)\b", re.S)
_RECALL_2 = re.compile(r"^(?:what|when|where|why|how)\s+(?:did|does|has|have|was|is|were)\s+"
                       r"(?P<who>[A-Za-zÀ-ÖØ-öø-ÿ'’.-]+)\s+(?:say|ask|mean|want|think)", re.I)
_FILLER = re.compile(r"^(?:that\b|to\b|about\b|if\b|whether\b|,|:|-|\s)+", re.I)


@dataclass
class Directive:
    kind: str                 # tell | recall | none
    target: str = ""          # the name as spoken
    message: str = ""
    private: bool = False
    verb: str = ""
    raw: str = ""

    def as_dict(self) -> dict:
        return {"kind": self.kind, "target": self.target, "message": self.message, "private": self.private,
                "verb": self.verb, "raw": self.raw}


def parse_directive(text: str, names: list[str] | None = None) -> Directive:
    """What a spoken line asks of Vár. A line not meant for her (no wake name at the start) is `none`."""
    raw = (text or "").strip()
    wake = names or wake_names()
    m = re.match(r"^(?:hey|ok|okay|hi)?[\s,]*(" + "|".join(re.escape(w) for w in wake) + r")\b[\s,:;-]*(?P<body>.+)$",
                 raw, re.I | re.S)
    if not m:
        return Directive("none", raw=raw)
    body = m.group("body").strip()
    private = bool(_PRIVATE.search(body))
    t = _TELL.match(body)
    if t:
        who = t.group("who").strip(" .,'’")
        rest = _PRIVATE.sub(" ", t.group("rest"))
        rest = _FILLER.sub("", rest).strip(" ,.")
        return Directive("tell", who, rest, private, t.group("verb").lower(), raw)
    r = _RECALL_2.match(body) or _RECALL.match(body)
    if r:
        return Directive("recall", r.group("who"), body, False, "recall", raw)
    return Directive("none", raw=raw)


# ── the meeting ─────────────────────────────────────────────────────────────────────────────────────────────

@dataclass
class Turn:
    n: int
    label: str
    person_id: str | None
    cluster: str
    start: float
    end: float
    confidence: float
    text: str = ""

    def as_dict(self) -> dict:
        return {"n": self.n, "label": self.label, "person_id": self.person_id, "cluster": self.cluster,
                "start": self.start, "end": self.end, "confidence": self.confidence, "text": self.text}


def _clock(t: float) -> str:
    return f"{int(t // 60):02d}:{int(t % 60):02d}"


class Meeting:
    def __init__(self, store: vi.Store, embedder: ep.Embedder | None = None, title: str = "meeting",
                 keep_turns: int = 6, transcribe=None, split_changes: bool = True, listen: bool = True,
                 change: float = 0.45):
        self.store = store
        # a view of a meeting that is already heard (a snapshot) needs no ear and loads no model
        self.embedder = (embedder or ep.default_embedder()) if listen else embedder
        self.ear = ep.Ear(self.embedder, split_changes=split_changes, change=change) if listen else None
        self.title = title
        self.keep = keep_turns
        self.transcribe = transcribe
        self.turns: list[Turn] = []
        self.by_speaker: dict[str, deque] = {}
        self.outbox: list[dict] = []
        self.started = dt.datetime.now(dt.timezone.utc)
        self.latency_ms: list[float] = []
        self._prints: dict[str, list] = {}

    # ── listen ──
    def feed(self, samples: np.ndarray, t0: float | None = None) -> list[dict]:
        """Sound in: new labelled turns out. Background never becomes a speaker (the ear drops it first)."""
        began = time.perf_counter()
        x = np.asarray(samples, dtype=np.float32)
        base = self.ear.offset if t0 is None else t0
        heard = self.ear.hear(x, t0=base)
        if t0 is None:
            self.ear.offset = base + len(x) / SR
        made: list[Turn] = []
        for h in heard:
            label, pid, conf = self._label(h)
            text = ""
            if self.transcribe is not None:
                a, b = int((h.start - base) * SR), int((h.end - base) * SR)
                try:
                    text = (self.transcribe(x[max(0, a):b]) or "").strip()
                except Exception:  # a failed transcription leaves the turn without words, not the meeting without it
                    text = ""
            turn = Turn(len(self.turns) + 1, label, pid, h.speaker_cluster, h.start, h.end, conf, text)
            self._add(turn)
            made.append(turn)
        self.latency_ms.append((time.perf_counter() - began) * 1000.0)
        # read after the whole stretch: a later turn may have named an earlier anonymous one of the same voice
        return [t.as_dict() for t in made]

    def _label(self, h: ep.Heard) -> tuple[str, str | None, float]:
        emb = np.asarray(h.embedding, dtype=np.float32)
        self._prints.setdefault(h.speaker_cluster, []).append(emb)
        v = self.store.identify(emb, engine=h.engine)
        if not v.known and len(self._prints[h.speaker_cluster]) >= 2:
            # the cluster's centroid is a steadier print than one turn
            v = self.store.identify(np.mean(self._prints[h.speaker_cluster], axis=0), engine=h.engine)
        if v.known:
            # one sure match names the whole cluster, earlier anonymous turns of it included
            self.bind_cluster(h.speaker_cluster, v.person_id, v.name)
            return v.name, v.person_id, round(v.score, 3)
        return h.speaker_cluster, None, h.confidence

    def attach_text(self, n: int, text: str) -> None:
        """Words that arrived after the turn did (a transcriber behind the ear)."""
        for t in self.turns:
            if t.n == n:
                t.text = text.strip()
                return
        raise KeyError(n)

    # ── name a stranger in the room: the consent-gated path lives in voice_tools; this relabels the meeting ──
    def bind_cluster(self, cluster: str, person_id: str, name: str) -> int:
        """After an explicit 'this is X': this meeting's turns of `cluster` carry the name from now back to the start."""
        moved = 0
        for t in self.turns:
            if t.cluster == cluster and t.person_id is None:
                t.label, t.person_id = name, person_id
                moved += 1
        if moved:
            self.by_speaker.pop(cluster, None)
            q = self.by_speaker.setdefault(name, deque(maxlen=self.keep))
            q.clear()
            q.extend([t for t in self.turns if t.label == name][-self.keep:])
        return moved

    def cluster_prints(self, cluster: str) -> list:
        return list(self._prints.get(cluster, []))

    def label_of(self, name: str) -> str | None:
        """Resolve a spoken name to a label present in this meeting: exact, then first name, then prefix."""
        want = name.strip().lower()
        labels = [t.label for t in self.turns]
        seen = list(dict.fromkeys(labels))
        for l in seen:
            if l.lower() == want:
                return l
        firsts = [l for l in seen if l.split()[0].lower() == want]
        if len(firsts) == 1:
            return firsts[0]
        if len(firsts) > 1:
            return None  # ambiguous: two people share the first name
        pre = [l for l in seen if l.lower().startswith(want) and not l.lower().startswith("speaker")]
        return pre[0] if len(pre) == 1 else None

    def candidates(self, name: str) -> list[str]:
        want = name.strip().lower()
        return [l for l in dict.fromkeys(t.label for t in self.turns) if want in l.lower()]

    # ── remember what each person said ──
    def last_turns(self, label: str, n: int | None = None) -> list[Turn]:
        q = list(self.by_speaker.get(label, []))
        return q[-(n or self.keep):]

    def what_said(self, name: str, n: int = 3) -> str:
        label = self.label_of(name)
        if label is None:
            c = self.candidates(name)
            if len(c) > 1:
                return f"More than one person fits {name}: {', '.join(c)}. Which one?"
            return f"I have not heard anyone called {name} in this meeting."
        said = [t for t in self.last_turns(label, n) if t.text]
        if not said:
            return f"{label} has spoken, but I have no words kept for it."
        return f"{label} said: " + " / ".join(f"[{_clock(t.start)}] {t.text}" for t in said)

    def last_question(self, label: str) -> Turn | None:
        qs = [t for t in self.by_speaker.get(label, []) if t.text.rstrip().endswith("?")]
        return qs[-1] if qs else (self.by_speaker.get(label) or [None])[-1]

    def room_summary(self, last: int = 10, clip: int = 90) -> str:
        """The room in a few lines: who spoke how often, and the last turns clipped. Not a model's summary: a
        deterministic one the reply can be built on."""
        if not self.turns:
            return "Nobody has spoken yet."
        counts: dict[str, int] = {}
        for t in self.turns:
            counts[t.label] = counts.get(t.label, 0) + 1
        who = ", ".join(f"{l} ({c})" for l, c in sorted(counts.items(), key=lambda kv: -kv[1]))
        tail = "; ".join(f"{t.label}: {t.text[:clip]}" for t in self.turns[-last:] if t.text)
        return f"Speakers: {who}. Latest: {tail or 'no words kept yet'}."

    def context_for(self, name: str) -> dict:
        """What a reply to `name` is built from: their own last turns, their last question, the room."""
        label = self.label_of(name)
        if label is None:
            return {"label": None, "turns": [], "question": None, "room": self.room_summary()}
        q = self.last_question(label)
        return {"label": label, "turns": [t.as_dict() for t in self.last_turns(label)],
                "question": q.as_dict() if q else None, "room": self.room_summary()}

    # ── talk back ──
    def direct(self, text: str, reply: str = "", names: list[str] | None = None) -> dict:
        """A spoken line to Vár: parse it, find the person, and queue the delivery. Returns what happened."""
        d = parse_directive(text, names)
        if d.kind == "none":
            return {"ok": False, "why": "not addressed to Vár", "directive": d.as_dict()}
        if d.kind == "recall":
            return {"ok": True, "directive": d.as_dict(), "answer": self.what_said(d.target)}
        label = self.label_of(d.target)
        if label is None:
            c = self.candidates(d.target)
            why = (f"more than one person fits {d.target}: {', '.join(c)}" if len(c) > 1
                   else f"{d.target} is not in this meeting")
            return {"ok": False, "why": why, "directive": d.as_dict()}
        message = (reply or d.message).strip()
        mode = "private" if d.private else "room"
        item = {"at": time.time(), "to": label, "person_id": next((t.person_id for t in self.turns if t.label == label), None),
                "mode": mode, "text": message if mode == "private" else f"{label}, {message}", "verb": d.verb}
        self.outbox.append(item)
        return {"ok": True, "directive": d.as_dict(), "delivery": item}

    # ── a meeting to disk and back (labels, times, words: no audio, no print) ──
    def snapshot(self) -> dict:
        return {"title": self.title, "started": self.started.isoformat(), "turns": [t.as_dict() for t in self.turns],
                "outbox": self.outbox}

    @classmethod
    def from_snapshot(cls, store: vi.Store, snap: dict, keep_turns: int = 6) -> "Meeting":
        m = cls(store, title=snap.get("title", "meeting"), keep_turns=keep_turns, listen=False)
        for d in snap.get("turns", []):
            m._add(Turn(d["n"], d["label"], d.get("person_id"), d.get("cluster", ""), d["start"], d["end"],
                        d.get("confidence", 0.0), d.get("text", "")))
        m.outbox = list(snap.get("outbox", []))
        return m

    def _add(self, turn: Turn) -> None:
        self.turns.append(turn)
        self.by_speaker.setdefault(turn.label, deque(maxlen=self.keep)).append(turn)

    def unname(self, person_id: str) -> int:
        """A forgotten (or wrongly named) person: their turns go back to the anonymous cluster label. The words stay."""
        moved = 0
        for t in self.turns:
            if t.person_id == person_id:
                t.label, t.person_id = t.cluster or "Speaker ?", None
                moved += 1
        self.by_speaker = {}
        for t in self.turns:
            self.by_speaker.setdefault(t.label, deque(maxlen=self.keep)).append(t)
        return moved

    def relabel(self, person_id: str, name: str) -> int:
        """A renamed person: every turn of theirs carries the new name."""
        moved = 0
        for t in self.turns:
            if t.person_id == person_id:
                t.label = name
                moved += 1
        self.by_speaker = {}
        for t in self.turns:
            self.by_speaker.setdefault(t.label, deque(maxlen=self.keep)).append(t)
        return moved

    # ── the record ──
    def grouped(self) -> list[dict]:
        """Consecutive turns by one speaker become one span, so a reader sees who said what in order."""
        out: list[dict] = []
        for t in self.turns:
            if out and out[-1]["label"] == t.label and t.start - out[-1]["end"] < 3.0:
                out[-1]["end"] = t.end
                out[-1]["text"] = (out[-1]["text"] + " " + t.text).strip()
            else:
                out.append({"label": t.label, "start": t.start, "end": t.end, "text": t.text})
        return out

    def transcript_text(self) -> str:
        lines = [f"# {self.title}", ""]
        for g in self.grouped():
            lines.append(f"[{_clock(g['start'])}] {g['label']}: {g['text'] or '…'}")
        return "\n".join(lines)

    def save(self, root: str | os.PathLike | None = None) -> Path:
        """Write the transcript and the turns (labels, times, words) to the home. No audio and no print goes in."""
        base = Path(root) if root else vi.home_root() / "state" / "meetings" / "voice"
        if vi._in_vault(base):
            raise PermissionError("a meeting record is never written into the vault")
        stamp = self.started.strftime("%Y%m%dT%H%M%SZ")
        slug = re.sub(r"[^a-z0-9]+", "-", self.title.lower()).strip("-") or "meeting"
        d = base / f"{stamp}-{slug}"
        d.mkdir(parents=True, exist_ok=True)
        (d / "transcript.md").write_text(self.transcript_text() + "\n")
        (d / "turns.jsonl").write_text("".join(json.dumps(t.as_dict()) + "\n" for t in self.turns))
        if self.outbox:
            (d / "outbox.jsonl").write_text("".join(json.dumps(o) + "\n" for o in self.outbox))
        for f in d.iterdir():
            os.chmod(f, 0o600)
        return d


# ── command line ───────────────────────────────────────────────────────────────────────────────────────────

def _stt():
    """faster-whisper on a numpy array: no file is written for the words."""
    from faster_whisper import WhisperModel
    model = WhisperModel(os.environ.get("YMIR_MEETING_STT_MODEL", "base"), device="cpu", compute_type="int8")

    def run(samples):
        segs, _ = model.transcribe(samples, beam_size=1, vad_filter=False)
        return " ".join(s.text.strip() for s in segs)
    return run


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else ""
    if cmd == "parse" and len(argv) > 2:
        print(json.dumps(parse_directive(" ".join(argv[2:])).as_dict()))
        return 0
    if cmd == "run" and len(argv) > 2:
        title = argv[argv.index("--title") + 1] if "--title" in argv else "meeting"
        m = Meeting(vi.Store(), title=title, transcribe=_stt() if "--stt" in argv else None)
        m.feed(ep.read_wav(argv[2]))
        print(m.transcript_text())
        return 0
    print("usage: meeting_ear.py run <wav> [--title T] [--stt] | parse \"<sentence>\"", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
