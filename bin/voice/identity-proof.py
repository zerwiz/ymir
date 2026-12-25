#!/usr/bin/env python3
"""identity-proof.py — measure the voice-identity pipeline on labelled audio (plan 450, the proofs of stages 1 to 4).

The audio is made here, never stored in the repository: a multi-speaker Piper voice (LibriTTS-R, hundreds of
distinct speakers) says fixed sentences, so every clip has a known speaker; background clips (hiss, tune, keyboard,
bark, hum) are synthesised. A recorded human clip (any wav you pass with `--real`) is added to the speech set when
given. Synthetic speakers are CLEANER and more consistent than people on a bad microphone, so these numbers prove
the pipeline works and find its thresholds; they do not promise the same error rates in a noisy room. The report
says so.

Usage:
  identity-proof.py corpus <dir> [--speakers 40]       make the labelled audio
  identity-proof.py gate <dir> [--real <wav> ...]      speech vs background: recall, false accept
  identity-proof.py speakers <dir>                     embedding time, cluster purity, enrol + stranger tests
  identity-proof.py meeting <dir>                      the scripted 3-speaker meeting, end to end
  identity-proof.py all <dir>                          corpus (if absent) and every proof, one JSON report
"""
# card:
#   id: identity-proof
#   does: measure speech vs background, speaker clusters, stranger false-accept and a scripted 3-person meeting on labelled audio
#   when: prove voice identity; measure speaker recognition; false accept rate; meeting diarisation proof
#   run: python3 bin/voice/identity-proof.py all <dir>
#   effect: read, write
#   test: bin/voice/tests/test_voice_identity.py
#   reason: plan 450 asks for measured proofs; the numbers come from this harness, not from claims
# end card
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("identity-proof.py — measure the voice-identity pipeline on labelled audio (plan 450).")
    raise SystemExit(0)

import json
import os
import shutil
import subprocess
import sys
import time
import wave
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import ear_print as ep  # noqa: E402

PIPER_MODEL = Path(os.environ.get("YMIR_PIPER_MULTI", str(Path.home() / ".local/share/piper-voices/en_US-libritts_r-medium.onnx")))
SR = ep.SR

SENTENCES = [
    "The meeting starts at nine, and we should review the budget before lunch.",
    "Please send the revised proposal to the whole team by the end of the week.",
    "I think the schedule is too tight, but we can move the second review to Thursday.",
    "Can you tell me what the customer said about the delivery last month?",
    "The new build passed every test, so we can ship it tomorrow morning.",
    "Let us talk about the plan for the next quarter and who will own each part.",
    "I would like to hear your opinion before we make the final decision today.",
    "She walked slowly along the river while the evening light faded over the hills.",
]
# the three people of the scripted meeting: invented names, Piper speaker ids
ROLE_IDS = {"operator": 5, "ada": 2, "bram": 9}
STRANGER_START = 100


def write_wav(path: Path, x: np.ndarray, sr: int = SR) -> None:
    pcm = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())


def say(speaker: int, lines: list[str], outdir: Path, prefix: str) -> list[Path]:
    outdir.mkdir(parents=True, exist_ok=True)
    stage = outdir / f".stage-{prefix}"
    stage.mkdir(exist_ok=True)
    for old in stage.glob("*.wav"):
        old.unlink()
    subprocess.run(["piper", "-m", str(PIPER_MODEL), "-s", str(speaker), "-d", str(stage)],
                   input="\n".join(lines) + "\n", text=True, check=True, capture_output=True)
    paths = []
    for i, p in enumerate(sorted(stage.glob("*.wav"))):
        x = ep.read_wav(p)
        dest = outdir / f"{prefix}-{i}.wav"
        write_wav(dest, x * (0.5 / max(0.05, float(np.abs(x).max()))))
        p.unlink()
        paths.append(dest)
    stage.rmdir()
    return paths


# ── background ───────────────────────────────────────────────────────────────────────────────────────────────

def background(rng: np.random.Generator, seconds: float = 4.0) -> dict[str, np.ndarray]:
    n = int(SR * seconds)
    t = np.arange(n) / SR
    out: dict[str, np.ndarray] = {}
    out["hiss"] = 0.2 * rng.standard_normal(n)
    pink = np.cumsum(rng.standard_normal(n))
    pink -= np.convolve(pink, np.ones(2000) / 2000, "same")
    out["rumble"] = 0.3 * pink / (np.abs(pink).max() + 1e-9)
    # a tune: held notes with harmonics, steady beat
    notes = [261.6, 329.6, 392.0, 329.6, 293.7, 349.2, 440.0, 349.2]
    tune = np.zeros(n)
    for i, f in enumerate(notes * 4):
        a, b = int(i * 0.5 * SR), int((i + 1) * 0.5 * SR)
        if a >= n:
            break
        tt = np.arange(min(b, n) - a) / SR
        env = np.exp(-3 * tt)
        tune[a:min(b, n)] += env * sum(np.sin(2 * np.pi * f * k * tt) / k for k in (1, 2, 3, 4))
    out["tune"] = 0.2 * tune / (np.abs(tune).max() + 1e-9)
    out["chord"] = 0.15 * (np.sin(2 * np.pi * 220 * t) + np.sin(2 * np.pi * 277 * t) + np.sin(2 * np.pi * 330 * t))
    # keyboard: short noise bursts at irregular gaps in near-silence
    kb = 0.002 * rng.standard_normal(n)
    pos = 0.1
    while pos < seconds - 0.1:
        a = int(pos * SR)
        m = int(0.012 * SR)
        burst = rng.standard_normal(m) * np.exp(-np.arange(m) / (0.003 * SR))
        kb[a:a + m] += 0.5 * burst
        pos += rng.uniform(0.08, 0.35)
    out["keyboard"] = kb
    # a bark: short harsh bursts with a falling pitch
    bark = 0.003 * rng.standard_normal(n)
    for start in (0.4, 0.9, 2.3, 2.8):
        a = int(start * SR)
        m = int(0.18 * SR)
        tt = np.arange(m) / SR
        ph = 2 * np.pi * np.cumsum(700 - 900 * tt) / SR
        burst = (np.sign(np.sin(ph)) * 0.5 + rng.standard_normal(m) * 0.25) * np.exp(-tt / 0.08)
        bark[a:a + m] += 0.6 * burst
    out["bark"] = bark
    # tv hum: mains hum with a slow noise swell
    out["hum"] = 0.15 * np.sin(2 * np.pi * 100 * t) + 0.05 * rng.standard_normal(n) * (1 + np.sin(2 * np.pi * 0.3 * t))
    return {k: v.astype(np.float32) for k, v in out.items()}


def cmd_corpus(outdir: Path, speakers: int = 40) -> None:
    outdir.mkdir(parents=True, exist_ok=True)
    manifest = {"speech": [], "background": [], "roles": ROLE_IDS}
    ids = list(ROLE_IDS.values()) + [STRANGER_START + 7 * i for i in range(max(0, speakers - len(ROLE_IDS)))]
    for sid in ids:
        who = next((r for r, v in ROLE_IDS.items() if v == sid), f"s{sid}")
        for i, p in enumerate(say(sid, SENTENCES, outdir, who)):
            manifest["speech"].append({"file": p.name, "speaker": who, "sentence": i})
    rng = np.random.default_rng(450)
    for name, x in background(rng).items():
        write_wav(outdir / f"bg-{name}.wav", x)
        manifest["background"].append({"file": f"bg-{name}.wav", "kind": name})
    (outdir / "manifest.json").write_text(json.dumps(manifest, indent=1))
    print(f"corpus: {len(manifest['speech'])} speech clips from {len(ids)} speakers, "
          f"{len(manifest['background'])} background clips -> {outdir}")


def _load(outdir: Path) -> dict:
    return json.loads((outdir / "manifest.json").read_text())


# ── stage 1 proofs ───────────────────────────────────────────────────────────────────────────────────────────

def cmd_gate(outdir: Path, real: list[str], real_bg: list[str] | None = None) -> dict:
    m = _load(outdir)
    gate = ep.SoundGate()
    speech = [gate.classify(ep.read_wav(outdir / r["file"])) for r in m["speech"]]
    rng = np.random.default_rng(7)
    noisy = []
    for row in m["speech"][::3]:  # speech with room noise 20 dB below it
        x = ep.read_wav(outdir / row["file"])
        noisy.append(gate.classify(x + (np.sqrt(np.mean(x ** 2)) / 10.0) * rng.standard_normal(len(x)).astype(np.float32)))
    bg = [(r["kind"], gate.classify(ep.read_wav(outdir / r["file"]))) for r in m["background"]]
    for path in real_bg or []:  # recorded background (a tune, a click track, noise): never speech
        x = ep.read_wav(path)
        for a, b in ep.turns(x, max_s=6.0, min_s=1.0, gap_s=9.9) or [(0.0, len(x) / SR)]:
            bg.append((Path(path).name + f"@{a:.0f}", gate.classify(x[int(a * SR): int(min(b, a + 6) * SR)])))
    realv = [(Path(r).name, gate.classify(ep.read_wav(r))) for r in real]
    report = {
        "speech_clips": len(speech),
        "speech_recall": round(sum(v.speech for v in speech) / len(speech), 4),
        "noisy_speech_recall": round(sum(v.speech for v in noisy) / max(1, len(noisy)), 4),
        "background_clips": len(bg),
        "background_false_accept": round(sum(v.speech for _, v in bg) / max(1, len(bg)), 4),
        "background_detail": {k: [v.label, v.score, v.speech] for k, v in bg},
        "real_speech_clips": {n: [v.label, v.score, v.speech] for n, v in realv},
        "missed_speech": [m["speech"][i]["file"] for i, v in enumerate(speech) if not v.speech][:8],
    }
    print(json.dumps(report, indent=1))
    return report


# ── stage 1 + 2 proofs ───────────────────────────────────────────────────────────────────────────────────────

def _prints(outdir: Path, emb: ep.Embedder) -> tuple[list[dict], list[float]]:
    rows, ms = [], []
    for row in _load(outdir)["speech"]:
        x = ep.read_wav(outdir / row["file"])
        t = time.perf_counter()
        e = emb.embed(x)
        ms.append((time.perf_counter() - t) * 1000.0)
        rows.append({**row, "emb": e, "seconds": len(x) / SR})
    return rows, ms


def cmd_speakers(outdir: Path) -> dict:
    import voice_identity as vi
    emb = ep.default_embedder()
    rows, ms = _prints(outdir, emb)
    warm = sorted(ms[1:])  # the first call loads kernels
    names = sorted({r["speaker"] for r in rows})

    same, diff = [], []
    for i in range(len(rows)):
        for j in range(i + 1, len(rows)):
            s = ep.cosine(rows[i]["emb"], rows[j]["emb"])
            (same if rows[i]["speaker"] == rows[j]["speaker"] else diff).append(s)
    same, diff = np.array(same), np.array(diff)

    order = sorted(rows, key=lambda r: (r["sentence"], r["speaker"]))
    cl = ep.Clusterer()
    assign = [(r["speaker"], cl.assign(r["emb"])[0]) for r in order]
    purity = sum(max(sum(1 for s, c in assign if c == k and s == who) for who in names)
                 for k in set(c for _, c in assign)) / len(assign)

    roles = list(ROLE_IDS)
    tmp = Path(os.environ.get("TMPDIR", "/tmp")) / f"vi-proof-{os.getpid()}"
    store = vi.Store(tmp)
    for who in roles:
        mine = [r["emb"] for r in rows if r["speaker"] == who and r["sentence"] < 4]
        store.enrol(who, who.title(), mine, source="enrolled", engine=emb.name)
    cal = [r["emb"] for r in rows if r["speaker"] not in roles and r["sentence"] < 4]
    for who in roles:
        store.calibrate(who, cal)
    held = [r for r in rows if r["sentence"] >= 4]
    right = wrong = unknown_known = stranger_named = stranger_n = known_n = 0
    for r in held:
        v = store.identify(r["emb"], engine=emb.name)
        if r["speaker"] in roles:
            known_n += 1
            if v.person_id == r["speaker"]:
                right += 1
            elif v.name:
                wrong += 1
            else:
                unknown_known += 1
        else:
            stranger_n += 1
            stranger_named += bool(v.name)
    # the control: with no threshold at all, the nearest known person is named for every stranger
    control_named = sum(1 for r in held if r["speaker"] not in roles
                        and max(store.score(r["emb"], p) for p in roles) > 0.0)
    store.forget("ada")
    forgot_named = sum(1 for r in held if r["speaker"] == "ada" and store.identify(r["emb"], engine=emb.name).name)
    report = {
        "engine": emb.name,
        "embed_ms_cpu": {"median": round(float(np.median(warm)), 1), "p95": round(float(np.percentile(warm, 95)), 1),
                         "clip_seconds_median": round(float(np.median([r["seconds"] for r in rows])), 1)},
        "same_speaker_cos": {"min": round(float(same.min()), 3), "p05": round(float(np.percentile(same, 5)), 3),
                             "mean": round(float(same.mean()), 3)},
        "different_speaker_cos": {"max": round(float(diff.max()), 3), "p95": round(float(np.percentile(diff, 95)), 3),
                                  "mean": round(float(diff.mean()), 3)},
        "cluster_join_threshold": cl.join,
        "cluster_purity": round(float(purity), 4),
        "clusters_made": len(cl.centroids),
        "speakers": len(names),
        "known_held_out": {"n": known_n, "named_right": right, "named_wrong": wrong, "reported_unknown": unknown_known},
        "stranger_held_out": {"n": stranger_n, "named": stranger_named,
                              "false_accept_rate": round(stranger_named / max(1, stranger_n), 4)},
        "control_no_threshold_stranger_named": {"n": stranger_n, "named": int(control_named)},
        "after_forget_ada_still_named": forgot_named,
        "note": "synthetic speakers are cleaner than people on a bad microphone: these numbers prove the pipeline and "
                "set thresholds; they do not promise the same error rates in a noisy room",
    }
    shutil.rmtree(tmp, ignore_errors=True)
    print(json.dumps(report, indent=1))
    return report


def cmd_meeting(outdir: Path) -> dict:
    import meeting_ear as me
    import voice_identity as vi
    emb = ep.default_embedder()
    m = _load(outdir)
    byspeaker: dict[str, list[Path]] = {}
    for row in m["speech"]:
        byspeaker.setdefault(row["speaker"], []).append(outdir / row["file"])
    tmp = Path(os.environ.get("TMPDIR", "/tmp")) / f"vi-meet-{os.getpid()}"
    store = vi.Store(tmp)
    for who in ROLE_IDS:
        store.enrol(who, who.title(), [emb.embed(ep.read_wav(p)) for p in byspeaker[who][:4]],
                    source="enrolled", engine=emb.name)
    cal = [emb.embed(ep.read_wav(p)) for k, ps in byspeaker.items() if k not in ROLE_IDS for p in ps[:4]]
    for who in ROLE_IDS:
        store.calibrate(who, cal)

    script = [("operator", 4), ("ada", 4), ("bram", 4), ("operator", 5), ("ada", 5), ("bram", 5)]
    bgc = ep.read_wav(outdir / "bg-tune.wav")
    gap = np.zeros(int(0.9 * SR), dtype=np.float32)
    pieces, truth, t = [], [], 0.0
    for k, (who, idx) in enumerate(script):
        if k == 3:  # a tune plays in the middle of the meeting
            pieces += [bgc, gap]
            t += len(bgc) / SR + 0.9
        x = ep.read_wav(byspeaker[who][idx])
        pieces += [x, gap]
        truth.append((who, round(t, 2), round(t + len(x) / SR, 2)))
        t += len(x) / SR + 0.9
    audio = np.concatenate(pieces)
    meeting = me.Meeting(store, embedder=emb, title="proof")
    t0 = time.perf_counter()
    events = meeting.feed(audio)
    wall = time.perf_counter() - t0
    def overlap(e, a, b):
        return max(0.0, min(e["end"], b) - max(e["start"], a)) / max(1e-6, e["end"] - e["start"])
    # a turn is attributed right when the event that mostly lies inside its span carries that person's id
    right = sum(1 for who, a, b in truth
                if (best := max(events, key=lambda e: overlap(e, a, b), default=None)) is not None
                and overlap(best, a, b) > 0.5 and best["person_id"] == who)
    if os.environ.get("YMIR_PROOF_VERBOSE"):
        print("truth ", truth)
        print("events", [(e["label"], e["person_id"], e["start"], e["end"]) for e in events])
    report = {"turns_expected": len(truth), "turns_attributed_right": right, "turns_heard": len(events),
              "background_rejected": len(meeting.ear.rejected),
              "audio_seconds": round(len(audio) / SR, 1), "wall_seconds": round(wall, 2),
              "realtime_factor": round(wall / (len(audio) / SR), 3)}
    print(json.dumps(report, indent=1))
    print(meeting.transcript_text())
    shutil.rmtree(tmp, ignore_errors=True)
    return report


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        print(__doc__)
        return 2
    cmd, d = argv[1], Path(argv[2])
    opts = {}
    for flag in ("--real", "--real-bg"):
        opts[flag] = [argv[i + 1] for i, a in enumerate(argv) if a == flag and i + 1 < len(argv)]
    n = int(argv[argv.index("--speakers") + 1]) if "--speakers" in argv else 40
    if cmd == "corpus":
        cmd_corpus(d, n)
    elif cmd == "gate":
        cmd_gate(d, opts["--real"], opts["--real-bg"])
    elif cmd == "speakers":
        cmd_speakers(d)
    elif cmd == "meeting":
        cmd_meeting(d)
    elif cmd == "all":
        if not (d / "manifest.json").exists():
            cmd_corpus(d, n)
        cmd_gate(d, opts["--real"], opts["--real-bg"])
        cmd_speakers(d)
        cmd_meeting(d)
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
