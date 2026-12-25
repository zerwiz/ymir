#!/usr/bin/env python3
"""ear_print.py — the ear's front end: speech or background, and a speaker print per turn (plan 450, stage 1).

What it does, in the order a sound meets it:

  1. SoundGate    decides whether a stretch of sound is a person speaking or background (music, keyboard,
                  hiss, a bark). Rejected sound never reaches the whisper or the model.
  2. Fbank        the 80-band log-mel features the speaker network wants (Kaldi's recipe, numpy only).
  3. Embedder     one fixed-size speaker print per utterance. The default engine is WeSpeaker ResNet34
                  (Apache-2.0, ONNX, CPU); `HashEmbedder` is the hermetic engine the tests use.
  4. turns()      split a long turn at silence into pieces a print can be taken from.
  5. Clusterer    group prints into `Speaker 1`, `Speaker 2` … with no names.
  6. Ear          all of it in one call: samples in, `{speaker_cluster, embedding, confidence, start, end}` out.

No raw audio is written anywhere by this file. A print is a vector; the sound it came from is gone.

Usage:
  ear_print.py selftest                      # the hermetic checks, no model needed
  ear_print.py gate <wav>                    # speech or background, with the numbers
  ear_print.py print <wav>                   # the clusters of one recording, as JSON lines
  ear_print.py path                          # where the speaker model is looked for
"""
# card:
#   id: ear-print
#   does: tell speech from background and take a speaker print per turn, clustering voices into Speaker N
#   when: speech or background; speaker embedding; diarise; which clip is a person talking
#   run: python3 bin/voice/ear_print.py gate <wav>
#   effect: read
#   test: bin/voice/tests/test_voice_identity.py
#   reason: the ear only had a turn detector; no door gave a print per turn
# end card
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("ear_print.py — the ear's front end: speech or background, and a speaker print per turn (plan 450).")
    raise SystemExit(0)

import hashlib
import json
import math
import os
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

SR = 16000
FRAME = 400          # 25 ms
HOP = 160            # 10 ms
MODEL_NAME = "wespeaker_en_voxceleb_resnet34_LM.onnx"

# ── where the speaker model lives (the same three variables as the turn detector) ────────────────────────────

def data_root() -> Path:
    base = os.environ.get("YMIR_RELEASES") or os.path.join(
        os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share"), "ymir")
    return Path(base)


def model_path() -> Path:
    """Mirrors ymir_speaker_model() in bin/voice/voice-model-lib.sh."""
    override = os.environ.get("YMIR_SPEAKER_MODEL")
    if override:
        return Path(override)
    models = os.environ.get("YMIR_VOICE_MODELS_DIR")
    folder = Path(models) if models else data_root() / "models" / "voice"
    return folder / MODEL_NAME


# ── audio in ────────────────────────────────────────────────────────────────────────────────────────────────

def read_wav(path: str | os.PathLike, sr: int = SR) -> np.ndarray:
    """A file as mono float32 in [-1, 1] at `sr`. ffmpeg does the resample; a rate is never guessed."""
    with tempfile.NamedTemporaryFile(suffix=".raw", delete=False) as tmp:
        raw = tmp.name
    try:
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(path), "-ac", "1", "-ar", str(sr), "-f", "s16le", raw],
                       check=True)
        data = np.frombuffer(Path(raw).read_bytes(), dtype=np.int16)
    finally:
        Path(raw).unlink(missing_ok=True)
    return data.astype(np.float32) / 32768.0


# ── features ────────────────────────────────────────────────────────────────────────────────────────────────

def _mel_banks(n_mels: int = 80, n_fft: int = 512, sr: int = SR, low: float = 20.0, high: float = SR / 2.0):
    def mel(f):
        return 1127.0 * np.log(1.0 + f / 700.0)

    fft_bins = n_fft // 2
    fmel = np.arange(n_mels + 2) * ((mel(high) - mel(low)) / (n_mels + 1)) + mel(low)
    freqs = sr / n_fft * np.arange(fft_bins)
    m = 1127.0 * np.log(1.0 + freqs / 700.0)
    banks = np.zeros((n_mels, fft_bins + 1), dtype=np.float32)
    for i in range(n_mels):
        left, centre, right = fmel[i], fmel[i + 1], fmel[i + 2]
        up = (m - left) / (centre - left)
        down = (right - m) / (right - centre)
        banks[i, :fft_bins] = np.maximum(0.0, np.minimum(up, down))
    return banks


_BANKS = _mel_banks()
_POVEY = (0.5 - 0.5 * np.cos(2 * np.pi * np.arange(FRAME) / (FRAME - 1))) ** 0.85


def fbank(samples: np.ndarray, cmn: bool = True) -> np.ndarray:
    """Kaldi-style 80-band log-mel, 25 ms / 10 ms, no dither, per-utterance mean removed. Shape (T, 80).

    The network was trained on exactly this recipe (WeSpeaker feature_normalize_type global-mean), and the
    test `test_ear_print.py` holds it against torchaudio's own Kaldi fbank when torchaudio is present."""
    x = np.asarray(samples, dtype=np.float32) * 32768.0
    if len(x) < FRAME:
        return np.zeros((0, 80), dtype=np.float32)
    n = 1 + (len(x) - FRAME) // HOP
    idx = np.arange(FRAME)[None, :] + HOP * np.arange(n)[:, None]
    f = x[idx].astype(np.float64)
    f -= f.mean(axis=1, keepdims=True)
    prev = np.concatenate([f[:, :1], f[:, :-1]], axis=1)
    f = (f - 0.97 * prev) * _POVEY
    spec = np.abs(np.fft.rfft(f, n=512, axis=1)) ** 2
    mels = spec.astype(np.float32) @ _BANKS.T
    out = np.log(np.maximum(mels, np.finfo(np.float32).eps)).astype(np.float32)
    return out - out.mean(axis=0, keepdims=True) if cmn else out


# ── 1 · speech or background ────────────────────────────────────────────────────────────────────────────────

@dataclass
class GateVerdict:
    speech: bool
    label: str                 # speech | music | keyboard | noise | quiet
    score: float               # 0..1, how much of it is a person talking
    features: dict = field(default_factory=dict)
    engine: str = "features"   # silero | features


def _frames(x: np.ndarray, size: int, hop: int) -> np.ndarray:
    n = 1 + max(0, (len(x) - size) // hop)
    idx = np.arange(size)[None, :] + hop * np.arange(n)[:, None]
    return x[np.minimum(idx, len(x) - 1)]


def vad_path() -> Path:
    """Mirrors ymir_vad_model() in bin/voice/voice-model-lib.sh: the same file the turn detector loads."""
    override = os.environ.get("YMIR_VAD_MODEL")
    if override:
        return Path(override)
    models = os.environ.get("YMIR_VOICE_MODELS_DIR")
    return (Path(models) if models else data_root() / "models" / "voice") / "silero_vad.onnx"


class SileroVad:
    """Silero's speech detector, the way its v5/v6 graph wants to be fed: float samples in [-1, 1], each 512-sample
    window preceded by the last 64 samples of the one before it. `ratio` is the share of windows it calls speech.

    (Measured 2026-12-25: speech 94-98 %; hiss, a tune, a chord, a keyboard, a bark, mains hum and three recorded
    music demos all 2 % or less. This is the gate's main road; it is the only part that can tell recorded music from a
    voice.)"""

    def __init__(self, path: str | os.PathLike | None = None):
        import onnxruntime as ort  # lazy
        p = Path(path) if path else vad_path()
        if not p.is_file():
            raise FileNotFoundError(f"turn detector not on this machine: {p}")
        opts = ort.SessionOptions()
        opts.inter_op_num_threads = opts.intra_op_num_threads = 1
        self._s = ort.InferenceSession(str(p), sess_options=opts, providers=["CPUExecutionProvider"])

    def probabilities(self, x: np.ndarray) -> np.ndarray:
        x = np.asarray(x, dtype=np.float32)
        state = np.zeros((2, 1, 128), dtype=np.float32)
        ctx = np.zeros(64, dtype=np.float32)
        sr = np.array(SR, dtype=np.int64)
        out = []
        for i in range(0, len(x) - 511, 512):
            frame = np.concatenate([ctx, x[i:i + 512]])[None]
            ctx = x[i + 448:i + 512]
            p, state = self._s.run(None, {"input": frame, "state": state, "sr": sr})
            out.append(float(p.reshape(-1)[0]))
        return np.asarray(out, dtype=np.float32)

    def ratio(self, x: np.ndarray, threshold: float = 0.5) -> float:
        p = self.probabilities(x)
        return float((p > threshold).mean()) if len(p) else 0.0


def _auto_vad() -> "SileroVad | None":
    if os.environ.get("YMIR_VOICE_GATE", "").lower() in ("features", "off"):  # the fallback road, by choice (tests)
        return None
    try:
        return SileroVad()
    except Exception:  # no onnxruntime, or no weights on this machine: the features road answers
        return None


class SoundGate:
    """One stretch of sound: a person talking, or background (music, a keyboard, hiss, a knock, a hum)?

    Two roads, and the verdict says which one decided (`engine`):

      silero    the turn detector's own network. A stretch is speech when at least `VAD_SHARE` of its windows are.
                This is what tells a tune from a voice; it is used whenever its weights and onnxruntime are here.
      features  a light fallback of four measured numbers, for a machine with no detector. It rejects what is plainly
                not a voice (hiss, a keyboard, a stationary hum or chord, held notes) and ACCEPTS what it cannot tell
                (recorded music with a beat passes it): a lost word costs more than a wasted print, and the speaker
                step after it then has the say. Its limits are measured and written in docs/features/voice-identity.md.

    `bin/voice/identity-proof.py gate` reports recall and false accept for both."""

    VAD_SHARE = 0.30
    ACCEPT = 0.42

    def __init__(self, vad="auto"):
        self.vad = _auto_vad() if vad == "auto" else vad

    def classify(self, samples: np.ndarray, vad: float | None = None) -> GateVerdict:
        x = np.asarray(samples, dtype=np.float32)
        if len(x) < SR // 5:
            return GateVerdict(False, "quiet", 0.0, {"seconds": round(len(x) / SR, 3)})
        rms = float(np.sqrt(np.mean(x ** 2)) + 1e-12)
        if rms < 1e-3:
            return GateVerdict(False, "quiet", 0.0, {"rms": rms})
        feats = self._features(x)
        if vad is None and self.vad is not None and len(x) >= 512:
            vad = self.vad.ratio(x)
        if vad is not None:
            feats["vad"] = round(float(vad), 3)
            if vad >= self.VAD_SHARE:
                return GateVerdict(True, "speech", round(float(vad), 3), feats, "silero")
            return GateVerdict(False, self._why(feats), round(float(vad), 3), feats, "silero")
        speech, label, score = self._by_features(feats)
        return GateVerdict(speech, label, round(score, 3), feats, "features")

    @staticmethod
    def _why(f: dict) -> str:
        if f["kurt"] > 9 and f["active"] < 0.35:
            return "keyboard"
        if f["flat"] > 0.12:
            return "noise"
        return "music"

    @staticmethod
    def _by_features(f: dict) -> tuple[bool, str, float]:
        if f["flat"] > 0.12:
            return False, ("keyboard" if f["kurt"] > 6 and f["active"] < 0.35 else "noise"), 0.1
        if f["dyn"] < 1.2:
            return False, "noise", 0.1
        if f["voiced"] > 0.3 and f["glide"] < 0.022:
            return False, "music", 0.15
        return True, "speech", 0.5 + 0.5 * _ramp(f["dyn"], 1.2, 2.6)

    def _features(self, x: np.ndarray) -> dict:
        fr = _frames(x, FRAME, HOP)
        env = np.sqrt(np.mean(fr ** 2, axis=1))
        loud = env > max(0.1 * env.max(), 2e-3)
        spec = np.abs(np.fft.rfft(fr[loud] * np.hanning(FRAME), n=512, axis=1)) ** 2 + 1e-12
        spec = spec[:, 4:200]  # ~125 Hz .. 6.2 kHz
        flat = float(np.mean(np.exp(np.mean(np.log(spec), axis=1)) / np.mean(spec, axis=1))) if len(spec) else 1.0
        ec = env - env.mean()
        kurt = float(np.mean(ec ** 4) / (np.mean(ec ** 2) ** 2 + 1e-12))
        glide, voiced = self._glide(x)
        fb = fbank(x)
        e = fb.mean(axis=1)
        act = fb[e > np.percentile(e, 30)] if len(fb) else fb
        dyn = float(act.std(axis=0).mean()) if len(act) > 2 else 0.0   # how much the spectrum moves: speech 2-3, a hum 0.5
        return {"active": round(float(loud.mean()), 3), "flat": round(flat, 4), "glide": round(glide, 3),
                "voiced": round(voiced, 3), "kurt": round(kurt, 2), "dyn": round(dyn, 3),
                "seconds": round(len(x) / SR, 2)}

    @staticmethod
    def _glide(x: np.ndarray) -> tuple[float, float]:
        """(mean absolute pitch step in octaves between neighbouring voiced frames, share of voiced frames)."""
        size, hop = 640, 320                       # 40 ms, 20 ms
        fr = _frames(x, size, hop).astype(np.float64)
        fr = fr - fr.mean(axis=1, keepdims=True)
        energy = np.sum(fr ** 2, axis=1)
        gate = energy > 0.05 * (energy.max() + 1e-12)
        lo, hi = SR // 400, SR // 70               # 400 Hz .. 70 Hz
        spec = np.fft.rfft(fr * np.hanning(size), n=2048, axis=1)
        ac = np.fft.irfft(np.abs(spec) ** 2, axis=1)[:, : hi + 1]
        norm = ac[:, lo:hi + 1] / (ac[:, 0] + 1e-12)[:, None]
        lag = norm.argmax(axis=1) + lo
        voiced = gate & (norm.max(axis=1) > 0.45)
        if voiced.sum() < 6:
            return 0.0, float(voiced.mean())
        f0 = SR / lag.astype(np.float64)
        run = np.flatnonzero(voiced)
        steps = [abs(math.log2(f0[b] / f0[a])) for a, b in zip(run[:-1], run[1:]) if b == a + 1]
        if len(steps) < 4:
            return 0.0, float(voiced.mean())
        return float(np.mean(steps)), float(voiced.mean())


def _ramp(v: float, lo: float, hi: float) -> float:
    return float(min(1.0, max(0.0, (v - lo) / (hi - lo))))


# ── 3 · the speaker print ───────────────────────────────────────────────────────────────────────────────────

class Embedder:
    """The contract: `embed(samples) -> unit vector`. `name` is recorded beside every profile so a profile made by
    one engine is never compared with a print from another."""
    name = "base"
    dim = 0

    def embed(self, samples: np.ndarray) -> np.ndarray:  # pragma: no cover - interface
        raise NotImplementedError


class OnnxEmbedder(Embedder):
    """WeSpeaker ResNet34 (VoxCeleb, Apache-2.0) on onnxruntime, CPU. One print is 256 numbers."""
    name = "wespeaker-resnet34-lm"
    dim = 256

    def __init__(self, path: str | os.PathLike | None = None, threads: int = 2):
        import onnxruntime as ort  # lazy: the hermetic tests never need it
        p = Path(path) if path else model_path()
        if not p.is_file():
            raise FileNotFoundError(f"speaker model not on this machine: {p} (bin/voice/voice-ensure.sh fetches it)")
        opts = ort.SessionOptions()
        opts.intra_op_num_threads = threads
        opts.inter_op_num_threads = 1
        self._s = ort.InferenceSession(str(p), sess_options=opts, providers=["CPUExecutionProvider"])
        self.path = p

    def embed(self, samples: np.ndarray) -> np.ndarray:
        feats = fbank(samples)
        if len(feats) < 40:  # under 0.4 s there is no voice to print
            raise ValueError("too short to print (under 0.4 s)")
        out = self._s.run(None, {"feats": feats[None].astype(np.float32)})[0][0]
        return _unit(out)


class HashEmbedder(Embedder):
    """A deterministic stand-in for tests: a print from the long-term spectrum and its spread. It tells a low voice
    from a high one and one tone from another; it is NOT a speaker network and is never used outside tests."""
    name = "hash-spectrum"
    dim = 64

    def embed(self, samples: np.ndarray) -> np.ndarray:
        feats = fbank(samples, cmn=False)
        if len(feats) < 20:
            raise ValueError("too short to print")
        v = np.log(np.exp(feats).mean(axis=0) + 1e-3)
        v = v[: self.dim] if len(v) >= self.dim else np.pad(v, (0, self.dim - len(v)))
        return _unit(v - v.mean())


def default_embedder() -> Embedder:
    """The real engine when its weights are on the shelf; a refusal, named, when they are not.
    `YMIR_SPEAKER_ENGINE=hash-test` picks the test stand-in (hermetic tests only; it is not a speaker network)."""
    if os.environ.get("YMIR_SPEAKER_ENGINE") == "hash-test":
        return HashEmbedder()
    return OnnxEmbedder()


def _unit(v) -> np.ndarray:
    v = np.asarray(v, dtype=np.float64).reshape(-1)
    n = np.linalg.norm(v)
    return (v / n if n else v).astype(np.float32)


def cosine(a, b) -> float:
    return float(np.dot(_unit(a), _unit(b)))


# ── 4 · turns ───────────────────────────────────────────────────────────────────────────────────────────────

def turns(samples: np.ndarray, max_s: float = 8.0, min_s: float = 0.8, gap_s: float = 0.35) -> list[tuple[float, float]]:
    """Cut a recording into spans a print can be taken from: split where it is quiet for `gap_s`, then cut any span
    still longer than `max_s` at its quietest moment. Returns [(start_s, end_s)]."""
    x = np.asarray(samples, dtype=np.float32)
    if len(x) < FRAME:
        return []
    env = np.sqrt(np.mean(_frames(x, FRAME, HOP) ** 2, axis=1))
    thr = max(0.06 * float(env.max()), 1.5e-3)
    loud = env > thr
    spans, start, quiet = [], None, 0
    need = max(1, int(gap_s * SR / HOP))
    for i, on in enumerate(loud):
        if on:
            if start is None:
                start = i
            quiet = 0
        elif start is not None:
            quiet += 1
            if quiet >= need:
                spans.append((start, i - quiet + 1))
                start, quiet = None, 0
    if start is not None:
        spans.append((start, len(loud)))
    out: list[tuple[float, float]] = []
    for a, b in spans:
        _cut(env, a, b, max_s * SR / HOP, out)
    return [(round(a * HOP / SR, 3), round(min(b * HOP + FRAME - HOP, len(x)) / SR, 3))
            for a, b in out if (b - a) * HOP / SR >= min_s]


def _cut(env, a: int, b: int, limit: float, out: list) -> None:
    if b - a <= limit:
        out.append((a, b))
        return
    lo, hi = a + int(limit * 0.4), min(b - int(limit * 0.2), a + int(limit))
    mid = lo + int(np.argmin(env[lo:hi])) if hi > lo else a + int(limit)
    _cut(env, a, mid, limit, out)
    _cut(env, mid, b, limit, out)


def split_on_change(samples: np.ndarray, embedder: "Embedder", span: tuple[float, float], win: float = 1.6,
                    hop: float = 0.4, change: float = 0.45, min_s: float = 0.8) -> list[tuple[float, float]]:
    """Cut one unbroken span where the VOICE changes (two people talking with no pause between them).

    A window of `win` seconds is printed every `hop` seconds; where the print of the window before and the window
    after a point are less than `change` alike, that point is a speaker change. Spans under 2 x `win` are left whole."""
    a, b = span
    if b - a < 2 * win:
        return [span]
    x = np.asarray(samples, dtype=np.float32)
    centres, prints = [], []
    t = a
    while t + win <= b + 1e-6:
        try:
            prints.append(embedder.embed(x[int(t * SR): int((t + win) * SR)]))
            centres.append(t + win / 2)
        except ValueError:
            pass
        t += hop
    if len(prints) < 4:
        return [span]
    gap = max(1, int(round(win / hop)))
    sims = []
    for i in range(len(prints) - gap):
        sims.append(float(np.dot(_unit(prints[i]), _unit(prints[i + gap]))))
    cuts = []
    i = 0
    while i < len(sims):
        if sims[i] < change:
            j = i
            while j + 1 < len(sims) and sims[j + 1] < change:
                j += 1
            k = i + int(np.argmin(sims[i:j + 1]))
            cuts.append(round((centres[k] + centres[k + gap]) / 2, 3))
            i = j + gap
        else:
            i += 1
    edges = [a] + [c for c in cuts if a + min_s < c < b - min_s] + [b]
    return [(edges[i], edges[i + 1]) for i in range(len(edges) - 1) if edges[i + 1] - edges[i] >= min_s] or [span]


# ── 5 · clusters with no names ──────────────────────────────────────────────────────────────────────────────

class Clusterer:
    """Online grouping of prints. A print joins the nearest cluster when it is at least `join` alike, else it opens
    `Speaker N`. A centroid is the running mean of its members, so one odd turn does not drag it far.

    `join` 0.75 was settled on 40 synthetic speakers (identity-proof.py speakers): below 0.70 different people are
    merged (purity 0.84 at 0.70, 0.56 at 0.60); at 0.75 purity is 0.95 and 0.94 of a person's turns land in one
    cluster; at 0.80 purity is 0.99 but one person is split into several. Merging two people is the worse error, so
    the default leans to splitting."""

    def __init__(self, join: float = 0.75):
        self.join = join
        self.centroids: list[np.ndarray] = []
        self.counts: list[int] = []

    def label(self, i: int) -> str:
        return f"Speaker {i + 1}"

    def assign(self, emb: np.ndarray) -> tuple[int, float]:
        """(cluster index, similarity to its centroid). A new cluster has similarity 1.0 to itself."""
        e = _unit(emb)
        if self.centroids:
            sims = [float(np.dot(e, _unit(c))) for c in self.centroids]
            best = int(np.argmax(sims))
            if sims[best] >= self.join:
                n = self.counts[best]
                self.centroids[best] = (self.centroids[best] * n + e) / (n + 1)
                self.counts[best] = n + 1
                return best, sims[best]
        self.centroids.append(e.astype(np.float64))
        self.counts.append(1)
        return len(self.centroids) - 1, 1.0


# ── 6 · the ear ─────────────────────────────────────────────────────────────────────────────────────────────

@dataclass
class Heard:
    speaker_cluster: str
    embedding: list
    confidence: float
    start: float
    end: float
    engine: str
    gate: dict

    def as_dict(self, with_embedding: bool = True) -> dict:
        d = {"speaker_cluster": self.speaker_cluster, "confidence": self.confidence,
             "start": self.start, "end": self.end, "engine": self.engine, "gate": self.gate}
        if with_embedding:
            d["embedding"] = self.embedding
        return d


class Ear:
    """Samples in; accepted utterances out. Background and too-short sound are counted, not printed."""

    def __init__(self, embedder: Embedder | None = None, gate: SoundGate | None = None,
                 clusterer: Clusterer | None = None, offset: float = 0.0, split_changes: bool = False,
                 change: float = 0.45):
        self.split_changes = split_changes
        self.change = change
        self.embedder = embedder or default_embedder()
        self.gate = gate or SoundGate()
        self.clusters = clusterer or Clusterer()
        self.offset = offset
        self.rejected: list[dict] = []
        self.last_ms = 0.0

    def hear(self, samples: np.ndarray, t0: float | None = None, vad=None) -> list[Heard]:
        x = np.asarray(samples, dtype=np.float32)
        base = self.offset if t0 is None else t0
        out: list[Heard] = []
        prev_span = -1
        spans = []   # (a, b, which unbroken stretch it was cut from)
        for k, span in enumerate(turns(x)):
            cut = split_on_change(x, self.embedder, span, change=self.change) if self.split_changes else [span]
            spans += [(a, b, k) for a, b in cut]
        for a, b, k in spans:
            piece = x[int(a * SR): int(b * SR)]
            v = self.gate.classify(piece, vad=vad(piece) if callable(vad) else vad)
            if not v.speech:
                self.rejected.append({"start": round(base + a, 3), "end": round(base + b, 3), "label": v.label,
                                      "score": v.score})
                continue
            t = time.perf_counter()
            try:
                emb = self.embedder.embed(piece)
            except ValueError:
                continue
            self.last_ms = (time.perf_counter() - t) * 1000.0
            idx, sim = self.clusters.assign(emb)
            h = Heard(self.clusters.label(idx), [round(float(v_), 5) for v_ in emb], round(sim, 4),
                      round(base + a, 3), round(base + b, 3), self.embedder.name, v.features)
            prev = out[-1] if out else None
            if prev is not None and prev_span == k and prev.speaker_cluster == h.speaker_cluster:
                # a cut that found the same voice on both sides was a false alarm: the turn is one turn again
                prev.end = h.end
                prev.confidence = min(prev.confidence, h.confidence)
                joined = x[int((prev.start - base) * SR): int((prev.end - base) * SR)]
                try:
                    prev.embedding = [round(float(v_), 5) for v_ in self.embedder.embed(joined)]
                except ValueError:
                    pass
                continue
            out.append(h)
            prev_span = k
        if t0 is None:
            self.offset = base + len(x) / SR
        return out


# ── command line ───────────────────────────────────────────────────────────────────────────────────────────

def _selftest() -> int:
    rng = np.random.default_rng(1)
    t = np.arange(SR * 2) / SR
    tone = (0.3 * np.sin(2 * np.pi * 220 * t)).astype(np.float32)
    noise = (0.2 * rng.standard_normal(SR * 2)).astype(np.float32)
    ok = True
    g = SoundGate()
    for name, x, want in (("tone", tone, False), ("noise", noise, False)):
        v = g.classify(x)
        print(("ok - " if v.speech == want else "not ok - ") + f"{name} is not speech ({v.label}, {v.score})")
        ok &= v.speech == want
    f = fbank(tone)
    print(("ok - " if f.shape[1] == 80 and len(f) == 198 else "not ok - ") + f"fbank shape {f.shape}")
    ok &= f.shape[1] == 80 and len(f) == 198
    return 0 if ok else 1


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else ""
    if cmd == "selftest":
        return _selftest()
    if cmd == "path":
        print(model_path())
        return 0
    if cmd in ("gate", "print") and len(argv) > 2:
        x = read_wav(argv[2])
        if cmd == "gate":
            for a, b in turns(x) or [(0.0, len(x) / SR)]:
                v = SoundGate().classify(x[int(a * SR): int(b * SR)])
                print(json.dumps({"start": a, "end": b, "speech": v.speech, "label": v.label, "score": v.score,
                                  "features": v.features}))
            return 0
        ear = Ear()
        for h in ear.hear(x):
            print(json.dumps(h.as_dict(with_embedding=False)))
        print(json.dumps({"rejected": ear.rejected, "embed_ms": round(ear.last_ms, 1)}))
        return 0
    print("usage: ear_print.py selftest | path | gate <wav> | print <wav>", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
