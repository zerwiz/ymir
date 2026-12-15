#!/usr/bin/env bash
# test_house_names.sh — the house's words are HEARD right (first) and SPOKEN right, name by name.
# Hermetic: a temporary private list, stub engine handlers. The real-audio proof is test_house_names_live.py.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
command -v python3 >/dev/null 2>&1 || { printf '1..0 # skip python3 is absent\n'; exit 0; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/home" YMIR_VOICE_HOME_NAMES="$T/heard-as.tsv" VOICE="$ROOT/bin/voice"
unset YMIR_VOICE_NAMES
printf '# private\nfarbox\t\t\tFar Box,Farbocks\n' >"$T/heard-as.tsv"
python3 - <<'PY'
import importlib.util, io, json, os, sys, threading, types, urllib.request
V = os.environ["VOICE"]; sys.path.insert(0, V)
import house_names as h
fail = 0
def check(good, label, why=""):
    global fail
    fail += not good
    print(("ok - " if good else "not ok - ") + label + ("" if good else f"  {why!r}"))

# ── heard ────────────────────────────────────────────────────────────────────
for written, _, _, spellings in h.rows():
    check(written in h.hotwords().split(", "), f"the ear is told the word {written}")
    for spelling in spellings:
        wrong, _, right = spelling.partition(">")
        want = f"open {right or written} now"
        got = h.heard(f"open {wrong} now")
        check(got == want, f"heard: '{wrong}' is written '{right or written}'", got)
for must in ("Bilskirnir", "Skírnir", "Gimlé", "Valaskjálf", "Hœnir", "Hávi", "Forseti", "Kvasir", "Nanna", "VEXA", "Vár", "pin"):
    check(must in h.hotwords().split(", "), f"{must} is in the list")
check(h.heard("Bill Skirny") == "Bilskirnir", "a split Bilskirnir is never read as Skírnir", h.heard("Bill Skirny"))
check(h.heard("it is a pain") == "it is a pain", "a pain that is a pain stays one")
check(h.heard("agent rodd-is-his-voice") == "agent rodd-is-his-voice", "a name inside an id is left alone")
public = [row[0] for row in h._rows(os.path.join(V, "house-names.tsv"))]
check("farbox" not in public and "farbox" in h.hotwords(), "the home's words are read beside the public list")
check(h.heard("Far Box") == "farbox", "a private word is put back too")

# ── spoken ───────────────────────────────────────────────────────────────────
for written, said, sounds, _ in h.rows():
    check(h.say(f"open {written}.", "piper") == f"open {said or written}.", f"Piper is given {said or written} for {written}")
    want = f"open [{written}](/{sounds}/)." if sounds else f"open {written}."
    check(h.say(f"open {written}.", "kokoro") == want, f"Kokoro is given the sounds of {written}")

# ── the engine: its ear and mouth are taught, through stub handlers ─────────
class Msg:
    def __init__(self, text): self.text = text
    def model_copy(self, update): return Msg(update["text"])
class Ear:
    def setup(self): self.gen_kwargs = {}
    def process(self, audio): yield Msg(audio)
class Mouth:
    def process(self, msg): yield getattr(msg, "text", None)
for name, cls, attr in (("STT.faster_whisper_handler", Ear, "FasterWhisperSTTHandler"),
                        ("TTS.kokoro_handler", Mouth, "KokoroTTSHandler")):
    parts = f"speech_to_speech.{name}".split(".")
    for i in range(1, len(parts) + 1):
        sys.modules.setdefault(".".join(parts[:i]), types.ModuleType(".".join(parts[:i])))
    setattr(sys.modules[".".join(parts)], attr, cls)
def load(file, name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(V, file))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return m
load("house-engine.py", "house_engine").teach()
ear = Ear(); ear.setup()
check("Bilskirnir" in ear.gen_kwargs.get("hotwords", ""), "the engine's ear carries the hotwords")
check([o.text for o in ear.process("ask Honer")] == ["ask Hœnir"], "the engine's ear puts a name back")
check(list(Mouth().process(Msg("ask Hœnir")))[0].startswith("ask [Hœnir](/"), "the engine's mouth says the name")
check(list(Mouth().process(object())) == [None], "an end-of-response passes the mouth untouched")

# ── the Piper door ───────────────────────────────────────────────────────────
sys.modules.setdefault("numpy", types.ModuleType("numpy"))
try:
    piper = load("piper-serve.py", "piper_serve")
    said = []
    srv = piper.make_server(0, lambda text: said.append(text) or ())
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    urllib.request.urlopen(urllib.request.Request(f"http://127.0.0.1:{srv.server_port}/v1/audio/speech",
                           data=json.dumps({"input": "open Bilskirnir"}).encode()), timeout=10).read()
    srv.shutdown()
    check(said == ["open Bill-skeer-neer"], "the Piper door respells the name", said)
except ImportError as exc:
    check(False, "the Piper door loads", str(exc))
sys.exit(1 if fail else 0)
PY
