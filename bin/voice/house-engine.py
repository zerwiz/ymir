#!/usr/bin/env python3
"""house-engine.py — the speech-to-speech engine, taught the house's words (bin/voice/house_names.py).

The engine takes no vocabulary or lexicon argument, so this starts it in the same process with two handlers
wrapped: the ear gets the names as hotwords and puts known mishearings back; the Kokoro mouth gets the respelling.
A third wrap (plan 450) gives the ear a speaker print per turn, so the voice can say who is talking.
An engine whose handlers have changed shape runs untaught, and says so.

  <engine venv>/bin/python bin/voice/house-engine.py serve <the engine's own arguments>
"""
# card:
#   id: house-engine
#   does: start the voice engine with the house's names taught to its ear and mouth
#   when: the voice engine is raised by voice-door
#   run: python3 bin/voice/house-engine.py serve
#   reason: the engine has no hotword or lexicon argument; voice-door starts it through this
#   effect: read, network
#   test: bin/voice/tests/test_house_names.sh
# end card
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("house-engine.py — the speech-to-speech engine, taught the house's words (bin/voice/house_names.py).")
    raise SystemExit(0)
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import house_names  # noqa: E402


def teach_ear() -> None:
    from speech_to_speech.STT.faster_whisper_handler import FasterWhisperSTTHandler as Ear
    setup, process = Ear.setup, Ear.process

    def taught_setup(self, *args, **kwargs):
        setup(self, *args, **kwargs)
        self.gen_kwargs["hotwords"] = house_names.hotwords()

    def taught_process(self, vad_audio):
        for out in process(self, vad_audio):
            text = getattr(out, "text", None)
            yield out.model_copy(update={"text": house_names.heard(text)}) if text else out

    Ear.setup, Ear.process = taught_setup, taught_process


def teach_identity() -> None:
    """Plan 450: after each utterance the ear hears, take its speaker print and label the turn (bin/voice/voice_tap.py).
    The tap never raises into the ear, and the sound is dropped the moment the print is taken."""
    import numpy as np
    import voice_tap
    from speech_to_speech.STT.faster_whisper_handler import FasterWhisperSTTHandler as Ear
    if not voice_tap.enabled():
        return
    process = Ear.process
    state = {"tap": None}

    def tapped_process(self, vad_audio):
        try:
            if state["tap"] is None:
                state["tap"] = voice_tap.LiveTap()
            audio = np.asarray(vad_audio.audio)
            if audio.dtype == np.int16:
                audio = audio.astype(np.float32) / 32768.0
            state["tap"].observe(audio)
        except Exception as exc:  # the ear comes first
            print(f"house-engine: voice identity skipped a turn ({exc})", file=sys.stderr)
        for out in process(self, vad_audio):
            text = getattr(out, "text", None)
            if text and state["tap"] is not None:
                state["tap"].attach_text(text)
            yield out

    Ear.process = tapped_process


def teach_mouth() -> None:
    from speech_to_speech.TTS.kokoro_handler import KokoroTTSHandler as Mouth
    process = Mouth.process

    def taught_process(self, tts_input):
        text = getattr(tts_input, "text", None)
        if text:
            tts_input = tts_input.model_copy(update={"text": house_names.say(text, "kokoro")})
        yield from process(self, tts_input)

    Mouth.process = taught_process


def teach() -> None:
    for part, lesson in (("ear", teach_ear), ("identity", teach_identity), ("mouth", teach_mouth)):
        try:
            lesson()
        except (ImportError, AttributeError) as exc:
            print(f"house-engine: the {part} runs without the house's names ({exc})", file=sys.stderr)


if __name__ == "__main__":
    teach()
    from speech_to_speech.cli import main

    sys.exit(main())
