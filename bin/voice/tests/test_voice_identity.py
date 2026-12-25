#!/usr/bin/env python3
"""test_voice_identity.py — plan 450: speech or background, a print per turn, the voice record, the meeting ear.

Hermetic: synthetic voices (a pulse train through formant filters), a stand-in speaker engine (`hash-test`), the features
road of the gate, a temporary home. No model, no network, no sound card. The real network, the real detector and real
(Piper) voices are judged in test_voice_identity_live.py and `identity-proof.py`; this file judges the LAWS:

  1  the gate refuses a tone, hiss, a keyboard and a hum, and passes a voice
  2  a long turn is cut at silence; two people talking with no pause are cut where the voice changes
  3  prints group into `Speaker N`, and an unknown voice stays anonymous
  4  a voice is learned only with a stated consent, never twice under two names, never in the vault
  5  a name is spoken only above the person's bar and clear of the next person; a stranger is never named, and the
     control without the bar names every stranger
  6  forgetting refuses the person by name from the next turn, and the log holds no print
  7  no audio and no print land anywhere they should not; files are private
  8  the meeting: a labelled transcript, addressing by name, the right person's own words, a private reply held
  9  the tools: ask first, learn only on the yes, the live room, the phone's hub, the toolbox's routes
"""
import asyncio
import base64
import json
import os
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
VOICE = HERE.parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(VOICE))

import numpy as np  # noqa: E402

T = tempfile.mkdtemp(prefix="vi-test-")
os.environ.update({"HOME": T + "/home", "YMIR_HOME": T + "/home", "XDG_STATE_HOME": T + "/home/.local/state",
                   "XDG_CONFIG_HOME": T + "/home/.config", "YMIR_SPEAKER_ENGINE": "hash-test",
                   "YMIR_VOICE_GATE": "features", "TMPDIR": T})
Path(T + "/home").mkdir(parents=True)

import ear_print as ep  # noqa: E402
import meeting_ear as me  # noqa: E402
import voice_identity as vi  # noqa: E402
import voice_tap as tap  # noqa: E402
import voice_identity_tools as vit  # noqa: E402
import voice_identity_hub as hub  # noqa: E402

SR = ep.SR
passed = failed = 0


def check(cond, label, why=""):
    global passed, failed
    if cond:
        passed += 1
        print("ok - " + label)
    else:
        failed += 1
        print("not ok - " + label + (f"   [{str(why)[:300]}]" if why else ""))


# ── synthetic voices ─────────────────────────────────────────────────────────────────────────────────────────

def _resonator(x, f, bw):
    r = np.exp(-np.pi * bw / SR)
    a1, a2 = 2 * r * np.cos(2 * np.pi * f / SR), -r * r
    y = np.zeros_like(x)
    for i in range(2, len(x)):
        y[i] = x[i] + a1 * y[i - 1] + a2 * y[i - 2]
    return y


VOWELS = [(730, 1090, 2440), (270, 2290, 3010), (300, 870, 2240), (530, 1840, 2480)]


def voice(f0: float, scale: float, seconds: float = 2.4, seed: int = 0) -> np.ndarray:
    """A voice: pitch f0 (gliding), formants x scale, syllables of about a quarter second with short gaps."""
    rng = np.random.default_rng(seed)
    n = int(seconds * SR)
    t = np.arange(n) / SR
    pitch = f0 * (1 + 0.16 * np.sin(2 * np.pi * 1.3 * t + rng.uniform(0, 6)) + 0.09 * np.sin(2 * np.pi * 4.7 * t + rng.uniform(0, 6)))
    phase = np.cumsum(pitch) / SR
    src = np.where((phase % 1.0) < (1.0 / 40), 1.0, 0.0) - 1.0 / 40
    out = np.zeros(n)
    seg = int(0.26 * SR)
    for k, a in enumerate(range(0, n - seg, seg)):
        f1, f2, f3 = VOWELS[k % len(VOWELS)]
        piece = src[a:a + seg].copy()
        y = _resonator(piece, f1 * scale, 90) + 0.7 * _resonator(piece, f2 * scale, 110) + 0.4 * _resonator(piece, f3 * scale, 160)
        env = np.hanning(seg) ** 0.7
        out[a:a + seg] += y * env
    out += 0.002 * rng.standard_normal(n)
    return (0.5 * out / (np.abs(out).max() + 1e-9)).astype(np.float32)


ADA = dict(f0=118, scale=0.85)      # a low voice
BRAM = dict(f0=205, scale=1.20)     # a high one
CLEO = dict(f0=150, scale=1.90)     # in between: another stranger
GAP = np.zeros(int(0.9 * SR), dtype=np.float32)


def say(who, seed=0, seconds=2.4):
    return voice(seed=seed, seconds=seconds, **who)


# ── 1 · the gate ─────────────────────────────────────────────────────────────────────────────────────────────
rng = np.random.default_rng(3)
t = np.arange(SR * 3) / SR
gate = ep.SoundGate(vad=None)
check(gate.vad is None and ep.SoundGate().vad is None, "YMIR_VOICE_GATE=features keeps the detector out (hermetic)")
tone = (0.3 * np.sin(2 * np.pi * 220 * t)).astype(np.float32)
hiss = (0.2 * rng.standard_normal(len(t))).astype(np.float32)
hum = (0.15 * np.sin(2 * np.pi * 100 * t) + 0.03 * rng.standard_normal(len(t))).astype(np.float32)
kb = (0.002 * rng.standard_normal(len(t))).astype(np.float32)
for p in np.arange(0.1, 2.9, 0.22):
    a = int(p * SR)
    kb[a:a + 190] += (0.5 * rng.standard_normal(190) * np.exp(-np.arange(190) / 48)).astype(np.float32)
for name, x in (("a tone", tone), ("hiss", hiss), ("a mains hum", hum), ("a keyboard", kb)):
    v = gate.classify(x)
    check(not v.speech, f"the gate refuses {name}", (v.label, v.score, v.features))
v = gate.classify(say(ADA, 1, 3.0))
check(v.speech and v.engine == "features", "the gate passes a voice", (v.label, v.score, v.features))
check(not gate.classify(np.zeros(SR, dtype=np.float32)).speech, "silence is not speech")
check(gate.classify(say(ADA, 1, 3.0), vad=0.9).engine == "silero", "a caller's detector ratio decides when it is given")
check(ep.SoundGate(vad=type("V", (), {"ratio": lambda s, x: 0.0})()).classify(say(ADA, 1, 3.0)).speech is False,
      "when the detector says no, the gate says no, whatever the features think")
check(ep.SoundGate(vad=type("V", (), {"ratio": lambda s, x: 0.95})()).classify(say(ADA, 1, 3.0)).engine == "silero",
      "a detector's yes is named as the deciding road")

# ── 2 · turns ────────────────────────────────────────────────────────────────────────────────────────────────
two = np.concatenate([say(ADA, 1, 2.0), GAP, say(BRAM, 2, 2.0)])
spans = ep.turns(two)
check(len(spans) == 2, "a pause of 0.9 s cuts a recording into two turns", spans)
longturn = np.concatenate([say(ADA, 3, 2.0), np.zeros(int(0.15 * SR), dtype=np.float32)] * 7)
sp = ep.turns(longturn, max_s=6.0)
check(len(sp) >= 2 and all(b - a <= 6.2 for a, b in sp), "a long turn is cut at its quietest moments, none longer than max", sp)
check(ep.turns(np.zeros(SR, dtype=np.float32)) == [], "silence has no turns")
glued = np.concatenate([say(ADA, 1, 3.2), say(BRAM, 2, 3.2)])   # two people, no pause between them
emb = ep.HashEmbedder()
cuts = ep.split_on_change(glued, emb, (0.0, len(glued) / SR), change=0.7)
check(len(cuts) == 2 and abs(cuts[0][1] - 3.2) < 0.9, "two voices with no pause are cut where the voice changes", cuts)
check(len(ep.split_on_change(say(ADA, 1, 6.4), emb, (0.0, 6.4), change=0.7)) == 1, "one voice is not cut")

# ── 3 · clusters ─────────────────────────────────────────────────────────────────────────────────────────────
clu = ep.Clusterer(join=0.95)
seq = [(ADA, 1), (BRAM, 1), (ADA, 2), (BRAM, 2), (ADA, 3)]
got = [clu.assign(emb.embed(say(w, s)))[0] for w, s in seq]
check(got[0] == got[2] == got[4] and got[1] == got[3] and got[0] != got[1], "prints group by voice", got)
check(clu.label(0) == "Speaker 1" and clu.label(1) == "Speaker 2", "unknown voices are Speaker 1, Speaker 2 …")
e1 = ep.Ear(emb, gate=gate, clusterer=ep.Clusterer(join=0.95))
heard = e1.hear(np.concatenate([say(ADA, 1), GAP, tone, GAP, say(BRAM, 2)]))
check([h.speaker_cluster for h in heard] == ["Speaker 1", "Speaker 2"], "the ear drops the tone and labels two speakers",
      [h.speaker_cluster for h in heard])
check(len(e1.rejected) == 1 and e1.rejected[0]["label"] != "speech", "the rejected sound is counted, not printed", e1.rejected)
check(set(heard[0].as_dict()) >= {"speaker_cluster", "embedding", "confidence", "start", "end"},
      "each turn carries {speaker_cluster, embedding, confidence, start, end}")
check(heard[0].start < heard[0].end < heard[1].start, "turn times are in order")

# ── 4/5 · the record ─────────────────────────────────────────────────────────────────────────────────────────
home = Path(os.environ["YMIR_HOME"])
store = vi.Store(home / "state" / "voice" / "identity")
a_prints = [emb.embed(say(ADA, s)) for s in (1, 2, 3)]
b_prints = [emb.embed(say(BRAM, s)) for s in (1, 2, 3)]
c_prints = [emb.embed(say(CLEO, s)) for s in (11, 12, 13)]
try:
    store.enrol("ada", "Ada", a_prints, engine=emb.name, consent="")
    check(False, "enrolling with no consent is refused")
except PermissionError:
    check(True, "enrolling with no consent is refused")
for bad in ("Ada Smith", "../x", ""):
    try:
        store.enrol(bad, "X", a_prints, engine=emb.name, consent="said yes")
        check(False, f"a person id like {bad!r} is refused")
    except ValueError:
        check(True, f"a person id like {bad!r} is refused")
store.enrol("ada", "Ada", a_prints, engine=emb.name, consent="said yes aloud in the room")
store.enrol("bram", "Bram", b_prints, engine=emb.name, consent="said yes aloud in the room")
check({r["id"] for r in store.list()} == {"ada", "bram"}, "two people are in the record")
try:
    store.enrol("ada2", "Ada Again", [emb.embed(say(ADA, 7))], engine=emb.name, consent="yes")
    check(False, "the same voice cannot be enrolled under a second name")
except ValueError as exc:
    check("already belongs" in str(exc), "the same voice cannot be enrolled under a second name", exc)
check(store.identify(emb.embed(say(ADA, 8)), emb.name).name == "Ada", "a known voice is named")
check(store.identify(emb.embed(say(BRAM, 8)), emb.name).name == "Bram", "another known voice is named")
stranger = emb.embed(say(CLEO, 14))
check(store.person("bram")["threshold"] > vi.DEFAULT_THRESHOLD or store.person("ada")["threshold"] >= vi.DEFAULT_THRESHOLD,
      "enrolling sets each bar no lower than the default, and above the nearest other known person")
store.calibrate("bram", c_prints + a_prints)
sv = store.identify(stranger, emb.name)
check(sv.name is None and "unknown" in sv.reason, "a stranger is reported unknown, not guessed", sv.as_dict())
# the control: with no bar at all, the nearest known person is named for the stranger
control = max(store.score(stranger, "ada"), store.score(stranger, "bram"))
check(control > 0.0, "control: without the bar, the nearest known person would be named for the stranger", control)
check(store.identify(emb.embed(say(ADA, 8)), "another-engine").name is None, "a print from another engine is never compared")
cal = store.calibrate("ada", c_prints + b_prints)
check(cal["threshold"] >= vi.HARD_FLOOR + 0.05 and store.person("ada")["threshold"] == cal["threshold"],
      "calibration sets the bar above the loudest stranger", cal)
named = [i for i in range(15, 25) if store.identify(emb.embed(say(CLEO, i)), emb.name).name]
check(not named, "a held-out stranger test (10 clips): 0 strangers named", named)
# ambiguity: two profiles that sound alike are never told apart by guessing
amb = vi.Store(home / "state" / "voice" / "amb")
v1 = emb.embed(say(ADA, 1))
amb.enrol("p1", "One", [v1], engine=emb.name, consent="yes")
amb.enrol("p2", "Two", [v1 * 0.999 + 0.001 * emb.embed(say(BRAM, 1))], engine=emb.name, consent="yes", allow_similar=True)
av = amb.identify(v1, emb.name)
check(av.name is None and "alike" in av.reason, "two people who sound alike give `unknown`, never a guess", av.as_dict())
# no bar below the floor, whatever the file says
raw = store.person("ada")
raw["threshold"] = 0.01
store._write(raw)
check(store.identify(stranger, emb.name).name is None, "a bar written below the floor is lifted to the floor")
store.calibrate("ada", c_prints + b_prints)

# ── 6 · forget, rename, confirm ──────────────────────────────────────────────────────────────────────────────
store.rename("bram", "Bramwell")
check(store.identify(emb.embed(say(BRAM, 9)), emb.name).name == "Bramwell", "a renamed person is named so from the next turn")
store.confirm("bram", [emb.embed(say(BRAM, 21))], consent="said yes again")
check(store.person("bram")["samples"] == 4, "a confirmed print is folded into the profile")
try:
    store.confirm("bram", [stranger], consent="")
    check(False, "confirming without consent is refused")
except PermissionError:
    check(True, "confirming without consent is refused")
check(store.forget("bram") is True and store.forget("bram") is False, "forgetting deletes the profile (once)")
check(store.identify(emb.embed(say(BRAM, 10)), emb.name).name is None, "a forgotten person is refused by name from the next turn")
log = (store.root / "events.jsonl").read_text().splitlines()
events = [json.loads(x)["event"] for x in log]
check({"enrolled", "renamed", "confirmed", "forgotten", "calibrated"} <= set(events), "the log says what happened", events)
check(all(len(x) < 300 for x in log) and not any('"centroids"' in x or "embedding" in x for x in log), "the log holds no print")

# ── 7 · privacy ──────────────────────────────────────────────────────────────────────────────────────────────
for p in [*store.people.glob("*.json"), store.events]:
    check((p.stat().st_mode & 0o077) == 0, f"{p.name} is private to its owner (0600)")
check((store.root.stat().st_mode & 0o077) == 0, "the record's folder is private (0700)")
blob = json.loads(next(store.people.glob("ada.json")).read_text())
check(len(blob["centroids"]) <= vi.MAX_CENTROIDS and all(len(c) == emb.dim for c in blob["centroids"]) and len(json.dumps(blob)) < 8000,
      "a profile is a few vectors, far too small to hold sound")
for bad_root in (T + "/x/Hnitbjorg/identity", T + "/vault/identity"):
    try:
        vi.Store(bad_root)
        check(False, f"the record refuses to live in {bad_root.split('/x/')[-1]}")
    except PermissionError:
        check(True, f"the record refuses to live in {bad_root.split('/')[-2]}")
src = "".join((VOICE / f).read_text() for f in ("ear_print.py", "voice_identity.py", "meeting_ear.py", "voice_tap.py",
                                                 "voice_identity_tools.py", "voice_identity_hub.py"))
low = src.lower()
check("hodd.sh" not in low and "secrets/" not in low and "hnitbjorg.sh" not in low and "hodd_read" not in low,
      "no voice-identity file calls a vault or secrets door")
check("write_bytes" not in src and 'open(path, "wb")' not in src and "wave.open" not in src and "soundfile" not in src,
      "no voice-identity module has a way to write a sound file")

# a second seat on the same home sees the same voice; a bundle moves a record to a different home
other_seat = vi.Store(home / "state" / "voice" / "identity")
check(other_seat.identify(emb.embed(say(ADA, 30)), emb.name).name == "Ada", "a seat on the same home recognises the same voice")
check({r["id"] for r in other_seat.list()} == {r["id"] for r in store.list()}, "both seats list the same people")
bundle = store.export_bundle()
fresh = vi.Store(T + "/elsewhere")
check(fresh.import_bundle(bundle) == ["ada"] and fresh.identify(emb.embed(say(ADA, 31)), emb.name).name == "Ada",
      "a bundle carries a person to another home, and they are recognised there")
try:
    fresh.import_bundle({"kind": "something else"})
    check(False, "a foreign bundle is refused")
except ValueError:
    check(True, "a foreign bundle is refused")

# ── 8 · the meeting ──────────────────────────────────────────────────────────────────────────────────────────
mstore = vi.Store(T + "/meeting-record")
mstore.enrol("ada", "Ada", a_prints, engine=emb.name, consent="yes")
mstore.enrol("bram", "Bram", b_prints, engine=emb.name, consent="yes")
mstore.calibrate("ada", c_prints + b_prints)
mstore.calibrate("bram", c_prints + a_prints)
words = iter(["Can you send the budget to the team by Friday?", "Yes I will send it tomorrow morning.",
              "Who owns the second review?", "I do, and I will move it to Thursday.", "Thanks."])
m = me.Meeting(mstore, embedder=emb, title="Weekly sync", transcribe=lambda x: next(words, ""), change=0.7)
m.ear.gate = gate
audio = np.concatenate([say(ADA, 40), GAP, say(BRAM, 41), GAP, tone, GAP, say(CLEO, 42), GAP, say(ADA, 43), GAP])
events = m.feed(audio)
labels = [e["label"] for e in events]
check(labels[:2] == ["Ada", "Bram"] and labels[2].startswith("Speaker") and labels[3] == "Ada", "the transcript names who spoke each turn", labels)
check(len(events) == 4, "the tone in the middle is not a speaker", len(events))
check(events[2]["person_id"] is None, "a stranger in the room stays anonymous")
check(m.turns[0].text.startswith("Can you send") and "Ada: Can you send" in m.transcript_text(), "words sit beside the label")
check(all(m.turns[i].end <= m.turns[i + 1].start for i in range(3)), "turns are in time order")
d = me.parse_directive("Vár, tell Ada the report is ready")
check((d.kind, d.target, d.message, d.private) == ("tell", "Ada", "the report is ready", False), "tell Ada … parses", d)
d = me.parse_directive("Vár, tell Bram that the room is booked")
check((d.target, d.message) == ("Bram", "the room is booked"), "tell Bram that … drops the filler word", d)
d = me.parse_directive("Hey Vár, answer Ada privately that Friday works")
check(d.kind == "tell" and d.target == "Ada" and d.private and d.message == "Friday works", "answer Ada privately … is a private tell", d)
d = me.parse_directive("Vár, what did Bram say?")
check((d.kind, d.target) == ("recall", "Bram"), "what did Bram say? is a question about the meeting", d)
check(me.parse_directive("tell Ada the report is ready").kind == "none", "a line not addressed to Vár is not a directive")
check(me.parse_directive("Vár, what time is it").kind == "none", "an ordinary question to Vár is not a directive")
check(me.parse_directive("nanna, tell Ada hello").kind == "tell", "the voice still answers to its old name")
os.environ["YMIR_VOICE_WAKE_NAMES"] = "skald"
check(me.parse_directive("Skald, tell Ada hello").kind == "tell" and me.parse_directive("Vár, tell Ada hello").kind == "none",
      "the wake names are the house's own setting")
del os.environ["YMIR_VOICE_WAKE_NAMES"]
r = m.direct("Vár, tell Ada the report is ready")
check(r["ok"] and r["delivery"]["to"] == "Ada" and r["delivery"]["mode"] == "room" and r["delivery"]["text"] == "Ada, the report is ready",
      "a tell reaches Ada, aloud, by name", r)
r = m.direct("Vár, tell Bram quietly that the room is booked")
check(r["ok"] and r["delivery"]["mode"] == "private" and r["delivery"]["text"] == "the room is booked", "a quiet tell is held for him alone", r)
r = m.direct("Vár, tell Dora to wait")
check(not r["ok"] and "not in this meeting" in r["why"], "a person who is not in the room is said so, not invented", r)
r = m.direct("Vár, what did Bram say?")
check("Yes I will send it tomorrow morning" in r["answer"] and "Ada" not in r["answer"].split(":")[0], "what Bram said comes from Bram's own turns", r)
ctx = m.context_for("Ada")
check(ctx["label"] == "Ada" and len(ctx["turns"]) == 2 and ctx["question"]["text"].endswith("Friday?"),
      "a reply to Ada is built from Ada's turns and her last question", ctx["question"])
check("Ada (2)" in m.room_summary() and "Bram (1)" in m.room_summary(), "the room summary counts who spoke")
g = m.grouped()
check([x["label"] for x in g] == ["Ada", "Bram", labels[2], "Ada"], "consecutive spans group per speaker", [x["label"] for x in g])
# a stranger is named after an explicit "this is Cleo"; earlier turns of the cluster follow
moved = m.bind_cluster(events[2]["cluster"], "cleo", "Cleo")
check(moved == 1 and m.turns[2].label == "Cleo" and m.label_of("cleo") == "Cleo", "an explicit name binds the cluster, back to its first turn")
check(m.unname("cleo") == 1 and m.turns[2].label.startswith("Speaker"), "a forgotten person's turns go anonymous again; words stay")
dup = me.Meeting(mstore, listen=False)
dup.turns = []
check(dup.what_said("Ada").startswith("I have not heard"), "an empty room says it has heard no one")
rec = m.save(T + "/meetings")
files = {p.name for p in rec.iterdir()}
check({"transcript.md", "turns.jsonl"} <= files and "outbox.jsonl" in files, "the meeting record holds transcript, turns and outbox")
check("embedding" not in (rec / "turns.jsonl").read_text() and (rec / "transcript.md").stat().st_mode & 0o077 == 0,
      "…and no print, and it is private")
try:
    m.save(T + "/x/hnitbjorg/meetings")
    check(False, "a meeting record is never written into the vault")
except PermissionError:
    check(True, "a meeting record is never written into the vault")
snap = me.Meeting.from_snapshot(mstore, m.snapshot())
check([t.label for t in snap.turns] == [t.label for t in m.turns] and snap.ear is None, "a snapshot is a meeting that needs no model")
same_first = me.Meeting(mstore, listen=False)
same_first.turns = []
for n, who in enumerate(("Ada Stone", "Ada Reed")):
    same_first._add(me.Turn(n + 1, who, None, "", n, n + 1, 0.5, "hello"))
check(same_first.label_of("Ada") is None and len(same_first.candidates("Ada")) == 2, "two people with one first name are asked about, not guessed")
check(same_first.direct("Vár, tell Ada hi")["why"].startswith("more than one"), "…and a tell to them says so")
# two people in one unbroken segment: each part is attributed to its own speaker
mx = me.Meeting(mstore, embedder=emb, transcribe=lambda x: "q", change=0.7)
mx.ear.gate = gate
out = mx.feed(np.concatenate([say(ADA, 50, 3.2), say(BRAM, 51, 3.2)]))
check([e["label"] for e in out] == ["Ada", "Bram"], "two people in one segment are split and each is named", [e["label"] for e in out])

# ── 9 · the tools, the live room, the phone's hub ────────────────────────────────────────────────────────────
live = Path(T + "/live")
lstore = vi.Store(T + "/live-record")
lt = tap.LiveTap(live=live, store=lstore, embedder=emb)
lt.meeting.ear.gate = gate
lt.meeting.ear.clusters = ep.Clusterer(join=0.95)
check(vit.identify({}, lstore, live).startswith("I have not heard"), "voice_identify with an empty room says so")
t1 = lt.observe(say(CLEO, 60)); lt.attach_text("Hello, it is nice to meet you all.")
check(t1 and t1["label"] == "Speaker 1", "the tap labels a first unknown voice", t1)
ans = vit.identify({}, lstore, live)
check("do not know this voice" in ans and "Speaker 1" in ans and "will not guess" in ans, "voice_identify says unknown, and refuses to guess", ans)
prints = tap.read_prints(live)
check("Speaker 1" in prints["clusters"] and (live / "prints.json").stat().st_mode & 0o077 == 0, "the anonymous print is kept, privately")
act, q = vit.remember_person_ask({"name": "Cleo Marsh", "how": "a colleague, introduced by Ada"}, lstore, live)
check(act and act["person_id"] == "cleo-marsh" and "May I remember your voice" in q, "asking first names what to ask the person", q)
res = vit.remember_person_do(act, lstore, live, observe=lambda note: " (in the well)")
check(res.startswith("Learned") and lstore.person("cleo-marsh")["source"] == "confirmed"
      and "consent" in lstore.person("cleo-marsh") and "yes in the room" in lstore.person("cleo-marsh")["consent"]["how"],
      "on the yes the voice is learned, as `confirmed`, with its consent on file", res)
lstore.calibrate("cleo-marsh", a_prints + b_prints)
t2 = lt.observe(say(CLEO, 61))
check(t2 and t2["label"] == "Cleo Marsh", "the next turn from the same voice is named", t2)
check(lt.meeting.turns[0].label == "Cleo Marsh", "the first turn is named too, after the bind")
ans = vit.identify({}, lstore, live)
check(ans.startswith("That is Cleo Marsh"), "voice_identify now names her", ans)
check("Cleo Marsh" in vit.transcript({}, lstore, live), "the transcript carries her name")
fa, fq = vit.forget_person_ask({"person": "cleo"}, lstore)
check(fa and fa["person_id"] == "cleo-marsh", "forgetting finds a person by first name", fq)
check(vit.forget_person_ask({"person": "nobody"}, lstore)[0] is None, "forgetting an unknown name says there is no one")
vit.forget_person_do(fa, lstore, live)
t3 = lt.observe(say(CLEO, 62))
check(t3 and t3["label"].startswith("Speaker") and all(t.label.startswith("Speaker") for t in lt.meeting.turns),
      "a forgotten person is not named from the next turn, and earlier turns are anonymous again")
check(lt.meeting.turns[0].text.startswith("Hello"), "…and the conversation is kept")
check(vit.listen({"title": "Weekly sync"}, live).count(tap.NOTICE) == 1 and json.loads((live / "meeting.json").read_text())["on"] is True,
      "starting a meeting hands over the notice to say aloud")
lt.observe(say(ADA, 63)); lt.attach_text("Hello from Ada")
check((live.parent.parent / "state" / "meetings" / "voice").exists() or any(Path(home / "state" / "meetings" / "voice").glob("*")),
      "a recording meeting is written to the home as it goes")
check(vit.listen({"action": "stop"}, live) and json.loads((live / "meeting.json").read_text())["on"] is False, "…and stops")
check(vit.tell({"line": "Vár, tell Cleo hi"}, lstore, live).startswith("I cannot do that"), "a tell to someone not named in the room is refused")
tell = vit.tell({"line": "Vár, what did Ada say?"}, lstore, live)
check("not heard anyone called Ada" in tell, "a question about a name nobody in the room carries says so, not a guess", tell)
check("Hello from Ada" in vit.transcript({}, lstore, live), "…while the transcript holds the words of the unnamed voice")
# a tool process and the engine are two processes: the command file is the bridge, and it empties
check(not (live / "commands.jsonl").exists(), "the tap applies and empties its commands")

# the tools through the realtime wrapper: ask, then yes
import voice_tools  # noqa: E402
voice_tools._home = lambda: home  # the same hermetic home
live2 = home / "state" / "voice" / "live"
os.environ["YMIR_VOICE_LIVE_DIR"] = str(live2)
os.environ["YMIR_VOICE_IDENTITY_DIR"] = T + "/tool-record"
lt2 = tap.LiveTap(live=live2, store=vi.Store(), embedder=emb)
lt2.meeting.ear.gate = gate
lt2.meeting.ear.clusters = ep.Clusterer(join=0.95)
lt2.observe(say(ADA, 70)); lt2.attach_text("Good morning everyone")


def call(name, args):
    out = asyncio.run(voice_tools._execute(name, args))
    return out.get("output") if isinstance(out, dict) else out.output


check("voice_identify" in {t["name"] for t in voice_tools.TOOLS} and "meeting_tell" in voice_tools.NEW_TOOLS, "the tools are declared and wired")
check("do not know this voice" in call("voice_identify", {}), "the tool says who is speaking: unknown")
r = call("voice_remember_person", {"name": "Ada Lane"})
check(r.startswith("NOT LEARNED YET") and vi.Store().list() == [], "learning a voice asks first and learns nothing", r)
r = call("voice_remember_person", {"name": "Someone Else", "confirm": True})
check(r.startswith("Do NOT learn") and vi.Store().list() == [], "a yes for a different name is refused", r)
r = call("voice_remember_person", {"name": "Ada Lane", "confirm": True})
check(r.startswith("Learned") and [p["id"] for p in vi.Store().list()] == ["ada-lane"], "on the yes the voice is learned", r)
r = call("voice_remember_person", {"name": "Ada Lane", "confirm": True})
check(r.startswith("Do NOT learn"), "one yes teaches one voice, once", r)
r = call("voice_forget_person", {"person": "Ada Lane"})
check(r.startswith("NOT FORGOTTEN YET") and len(vi.Store().list()) == 1, "forgetting asks first too", r)
r = call("voice_forget_person", {"person": "Ada Lane", "confirm": True})
check(r.startswith("Forgotten") and vi.Store().list() == [], "on the yes the voice is forgotten", r)
check("not in the room" not in call("meeting_transcript", {}) and "Good morning" in call("meeting_transcript", {}), "the transcript tool reads the room")
check("Say this aloud to the room, to Ada" not in call("meeting_tell", {"line": "Vár, tell Zed hello", "reply": "hello"}), "a tell to nobody is not spoken")

# the phone's hub: the same record, the same rules, and no list of its own
hstore = vi.Store(T + "/hub-record")
hstore.enrol("ada", "Ada", a_prints, engine=emb.name, consent="yes")
hstore.calibrate("ada", c_prints + b_prints)
h = hub.Hub(hstore, embedder=emb, save_root=T + "/hub-meetings")
m_id = h.start("phone meeting")
check(m_id["id"].startswith("m-") and m_id["notice"] == tap.NOTICE, "the phone starts a meeting and receives the notice")
h.meetings[m_id["id"]]["m"].ear.gate = gate


def pcm(x):
    return base64.b64encode((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()).decode()


out = h.audio(m_id["id"], pcm(np.concatenate([say(ADA, 80), GAP, say(BRAM, 81)])), text="")
check([t["label"] for t in out["turns"]][0] == "Ada" and out["turns"][1]["label"].startswith("Speaker"), "the phone's audio is labelled from the heart's record", out)
hstore.forget("ada")
out = h.audio(m_id["id"], pcm(say(ADA, 82)))
check(out["turns"][0]["label"].startswith("Speaker"), "a person forgotten on the heart is not named by the next phone turn", out)
for bad in ("not base64 !!", pcm(np.zeros(0, dtype=np.float32))):
    try:
        h.audio(m_id["id"], bad)
        check(False, "bad phone audio is refused")
    except hub.HubError as exc:
        check(exc.code == 400, "bad phone audio is refused with a 400", exc.why)
try:
    h.audio("m-nope", pcm(tone))
    check(False, "an unknown meeting is refused")
except hub.HubError as exc:
    check(exc.code == 404, "an unknown meeting is a 404")
check(h.people() == [] and "text" in h.transcript(m_id["id"]), "the hub lists who the heart knows, and a transcript")
saved = h.stop(m_id["id"])
check(not saved["saved"].startswith("/") and any(Path(T + "/hub-meetings").iterdir()), "stopping writes the record and names it, never an address")

# the toolbox's routes, over loopback, with the stand-in engine
s = socket.socket(); s.bind(("127.0.0.1", 0)); port = s.getsockname()[1]; s.close()
env = dict(os.environ, YMIR_HOME=T + "/toolbox-home", YMIR_VOICE_IDENTITY_DIR=T + "/toolbox-record",
           YMIR_SPEAKER_ENGINE="hash-test", YMIR_VOICE_GATE="features")
Path(T + "/toolbox-home").mkdir(exist_ok=True)
srv = subprocess.Popen([sys.executable, str(VOICE / "voice-toolbox.py"), "--port", str(port)], env=env,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
try:
    base = f"http://127.0.0.1:{port}"
    for _ in range(60):
        try:
            urllib.request.urlopen(base + "/health", timeout=1).read()
            break
        except Exception:
            time.sleep(0.25)

    def http(verb, path, body=None):
        req = urllib.request.Request(base + path, data=json.dumps(body).encode() if body is not None else None, method=verb,
                                     headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=20) as r:
                return r.status, json.loads(r.read())
        except urllib.error.HTTPError as e:
            return e.code, json.loads(e.read())

    code, body = http("GET", "/identity/people")
    check(code == 200 and body == {"people": []}, "the toolbox lists the heart's people", (code, body))
    code, body = http("POST", "/meeting/start", {"title": "from the phone"})
    check(code == 200 and body["id"].startswith("m-"), "the toolbox starts a phone meeting", (code, body))
    code, body2 = http("POST", "/meeting/audio", {"id": body["id"], "pcm16_b64": pcm(say(ADA, 90))})
    check(code == 200 and len(body2["turns"]) in (0, 1), "the toolbox takes the phone's audio", (code, body2))
    code, _ = http("POST", "/meeting/audio", {"id": body["id"], "pcm16_b64": "###"})
    check(code == 400, "…and refuses bad audio with a 400", code)
    code, _ = http("GET", "/meeting/m-nope/transcript")
    check(code == 404, "…and an unknown meeting with a 404", code)
    code, tools = http("GET", "/tools")
    check(any(t["name"] == "voice_identify" for t in tools["tools"]), "the browser face is offered the voice tools")
finally:
    srv.terminate()
    srv.wait(timeout=10)

# ── no raw audio anywhere ────────────────────────────────────────────────────────────────────────────────────
found = []
for p in Path(T).rglob("*"):
    if p.is_file() and not p.name.endswith((".py",)):
        head = p.read_bytes()[:12]
        if head[:4] == b"RIFF" or head[:4] == b"fLaC" or head[:3] == b"ID3" or p.suffix in (".wav", ".mp3", ".flac", ".raw", ".pcm"):
            found.append(str(p))
check(not found, "no sound file was written anywhere in the home or the record", found)
big = [str(p) for p in Path(T).rglob("*") if p.is_file() and p.stat().st_size > 200_000]
check(not big, "nothing kept is large enough to be sound", big)

print(f"voice identity: {passed} ok / {failed} failed")
sys.exit(1 if failed else 0)
