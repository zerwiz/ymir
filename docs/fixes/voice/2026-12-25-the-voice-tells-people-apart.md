# The voice tells people apart (plan 450)

**What was missing.** The ear returned one string per segment. No speaker print, no voice record, no diarisation, no way
to address a person in a room. Main had none of plan 450 (checked before building).

**What changed.**
- `bin/voice/ear_print.py`: the gate (Silero, with a feature fallback), Kaldi fbank in numpy (held against torchaudio),
  the speaker network (WeSpeaker ONNX), turn cutting, change-point cutting, clustering.
- `bin/voice/voice_identity.py`: the voice record, with consent, floors, calibration, forget, export and import.
- `bin/voice/meeting_ear.py`: labelled transcript, address-by-name, per-speaker context, private replies.
- `bin/voice/voice_tap.py` and `house-engine.py`: the engine's ear takes a print per turn and writes the live room.
- Six tools in `voice_tools.py`: `voice_identify`, `voice_remember_person`, `voice_forget_person`, `meeting_listen`,
  `meeting_transcript`, `meeting_tell`; the two that change the record ask first.
- `voice_identity_hub.py` and routes on `voice-toolbox.py`: the phone's meeting ear on the heart's one record.
- `voice-model-lib.sh`, `voice-ensure.sh`: the speaker network is fetched, checksummed and shown in `status`.

**Found on the way, not changed.** `bin/voice/ymir-vad.py` feeds Silero int16 values and no 64-sample context, so its
`watch` and `say` read near zero for real speech; only its silence self-test passes. The gate here feeds the model
correctly. Also `test_voice_skills.sh` fails on this base (`head_proxy.with_skills` is absent).

**Decisions taken by default** (plan 450 asked for the Allfather's word): see docs/features/voice-identity.md.

**Tests.** `test_voice_identity.py` (133 checks: gate, cuts, clusters, consent, thresholds with the no-bar control, forget,
privacy, vault refusal, no sound written, meeting, tools, hub, toolbox routes) and `test_voice_identity_live.py`.
