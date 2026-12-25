#!/usr/bin/env python3
"""test_voice_identity_live.py — plan 450 on REAL models: Silero's detector, the WeSpeaker network and Piper voices.

The hermetic laws are in test_voice_identity.py. This file runs the same pipeline on the real engines and on audio made
here by Piper's multi-speaker voice (LibriTTS-R: hundreds of distinct speakers), so each clip has a known speaker. It skips
(exit 0, `skip`) when onnxruntime, the speaker network, the detector or Piper is not on this machine.

What it holds the pipeline to (the plan's own numbers, on a small corpus so it runs in about a minute):
  * speech recall of the gate ≥ 0.98, and 0 of the background clips accepted;
  * an embedding under 250 ms on the CPU for a 3 s clip (the plan's 150 ms is the card's; the report prints the CPU time);
  * 0 held-out strangers named, while the control without a bar names them all;
  * a forgotten person is not named; the scripted 3-person meeting attributes at least 5 of 6 turns and drops the tune.
"""
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
VOICE = HERE.parent
sys.dont_write_bytecode = True


def skip(why):
    print(f"1..0 # skip {why}")
    raise SystemExit(0)


try:
    import numpy  # noqa: F401
    import onnxruntime  # noqa: F401
except ImportError:
    venv = os.environ.get("YMIR_VOICE_VENV") or os.path.expanduser("~/venvs/s2s")
    py = os.path.join(venv, "bin", "python")
    if os.environ.get("YMIR_LIVE_REEXEC") or not os.access(py, os.X_OK):
        skip("onnxruntime is absent")
    os.environ["YMIR_LIVE_REEXEC"] = "1"
    os.execv(py, [py, *sys.argv])

sys.path.insert(0, str(VOICE))
T = tempfile.mkdtemp(prefix="vi-live-")
os.environ.update({"HOME": os.environ.get("HOME", T), "TMPDIR": T, "YMIR_HOME": T + "/home"})
os.environ.pop("YMIR_VOICE_GATE", None)
os.environ.pop("YMIR_SPEAKER_ENGINE", None)
import ear_print as ep  # noqa: E402

if not ep.model_path().is_file() or not ep.vad_path().is_file():
    skip("the speaker network or the turn detector is not on this machine (bin/voice/voice-ensure.sh install)")
if not shutil.which("piper") or not Path(os.environ.get("YMIR_PIPER_MULTI", Path.home() / ".local/share/piper-voices/en_US-libritts_r-medium.onnx")).is_file():
    skip("piper or its multi-speaker voice is absent")

spec = importlib.util.spec_from_file_location("identity_proof", VOICE / "identity-proof.py")
proof = importlib.util.module_from_spec(spec)
spec.loader.exec_module(proof)

passed = failed = 0


def check(cond, label, why=""):
    global passed, failed
    if cond:
        passed += 1
        print("ok - " + label)
    else:
        failed += 1
        print("not ok - " + label + (f"   [{str(why)[:300]}]" if why else ""))


corpus = Path(T) / "corpus"
try:
    proof.cmd_corpus(corpus, speakers=14)
    import io
    import contextlib
    with contextlib.redirect_stdout(io.StringIO()):
        g = proof.cmd_gate(corpus, [])
        sp = proof.cmd_speakers(corpus)
        mt = proof.cmd_meeting(corpus)
finally:
    pass

check(g["speech_recall"] >= 0.98, "the gate keeps real speech (recall ≥ 0.98)", g["speech_recall"])
check(g["background_false_accept"] == 0.0, "the gate accepts none of the background clips", g["background_detail"])
check(all(v[1] != "speech" or not v[2] for v in g["background_detail"].values()), "…each one named as what it is")
check(sp["embed_ms_cpu"]["median"] < 250, f"an embedding takes {sp['embed_ms_cpu']['median']} ms on the CPU (3 s clip)", sp["embed_ms_cpu"])
check(sp["stranger_held_out"]["named"] == 0, "no held-out stranger is named", sp["stranger_held_out"])
check(sp["control_no_threshold_stranger_named"]["named"] == sp["control_no_threshold_stranger_named"]["n"] > 0,
      "control: without the bar every stranger is named, so the bar is what protects", sp["control_no_threshold_stranger_named"])
check(sp["known_held_out"]["named_wrong"] == 0 and sp["known_held_out"]["named_right"] >= 0.7 * sp["known_held_out"]["n"],
      "known people are named right and never as someone else", sp["known_held_out"])
check(sp["after_forget_ada_still_named"] == 0, "a forgotten person is refused by name")
check(sp["cluster_purity"] >= 0.9, "clusters are pure at the shipped join", sp["cluster_purity"])
check(mt["turns_attributed_right"] >= 5 and mt["turns_heard"] == mt["turns_expected"] and mt["background_rejected"] >= 1,
      "the scripted 3-person meeting is attributed and the tune is dropped", mt)
check(mt["realtime_factor"] < 1.0, f"the meeting is labelled faster than real time ({mt['realtime_factor']}x)", mt)
shutil.rmtree(T, ignore_errors=True)
print(f"voice identity live: {passed} ok / {failed} failed")
sys.exit(1 if failed else 0)
