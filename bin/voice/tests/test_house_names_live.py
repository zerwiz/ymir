#!/usr/bin/env python3
"""test_house_names_live.py — real audio: every name spoken by the mouth, heard by the engine's own ear.

Kokoro says each word, the engine's FasterWhisperSTTHandler (taught by house-engine.py) hears it. No sound is played
and no running voice is touched. Run it with the engine's python, on a machine that has the engine:

    <venv>/bin/python bin/voice/tests/test_house_names_live.py
"""
import importlib.util
import sys
from pathlib import Path
from types import SimpleNamespace

VOICE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(VOICE))
import house_names as h  # noqa: E402

try:
    import numpy as np
    from kokoro import KPipeline
    from speech_to_speech.STT.faster_whisper_handler import FasterWhisperSTTHandler as Ear
except ImportError as exc:
    print(f"1..0 # skip the engine is not in this python ({exc})")
    raise SystemExit(0)

spec = importlib.util.spec_from_file_location("house_engine", VOICE / "house-engine.py")
engine = importlib.util.module_from_spec(spec)
spec.loader.exec_module(engine)
engine.teach_ear()
ear = Ear.__new__(Ear)
ear.setup(model_name="small", device="cpu", compute_type="int8", gen_kwargs={"language": "en"})
mouth = KPipeline(lang_code="a", repo_id="hexgrad/Kokoro-82M", device="cpu")


def hear(text: str) -> str:
    audio = np.concatenate([np.asarray(x[2]) for x in mouth(text, voice="af_heart")])
    audio = np.interp(np.arange(0, len(audio), 1.5), np.arange(len(audio)), audio).astype("float32")
    turn = SimpleNamespace(audio=audio, mode="final", runtime_config=None, turn_id="t", turn_revision=1,
                           speech_end_at_s=None)
    return " ".join(out.text for out in ear.process(turn))


fail = 0
for written, _, _, _ in h.rows():
    got = hear(h.say(f"Please open {written} for me.", "kokoro"))
    good = written.lower() in got.lower()
    fail += not good
    print(f"{'ok' if good else 'not ok'} - {written}: heard '{got}'")
raise SystemExit(1 if fail else 0)
