# Voice identity: who is talking, and a meeting ear

Vár, the voice in Rödd, can tell a person talking from background sound, know people by their voice when they have
agreed to it, and listen to a meeting while saying who said each sentence.

## What you can say

- "Who is speaking?" — Vár answers with a name only when she knows the voice. Otherwise she says it is unknown and
  calls it `Speaker 2`. She never guesses a name from the words said.
- "That is Ada." — Vár asks Ada herself: *"May I remember your voice as Ada?"* Only on Ada's yes does she learn it.
  Next turn, "who is this?" says Ada.
- "Forget Ada's voice." — Vár asks, then deletes the profile. From the next turn Ada is not named. The
  conversation stays.
- "Start a meeting." — Vár says the notice aloud (*the house keeps a voice print only of a person who has agreed,
  never the sound itself*), then labels every turn.
- "Vár, tell Ada the report is ready." — said aloud to the room, Ada's name first. "…tell Ada privately…" is held
  for Ada and not spoken. "Vár, what did Bram say?" is answered from Bram's own turns.

## What is kept

| Kept | Where | Not kept |
|---|---|---|
| a person's name, 1 to 3 voice prints (256 numbers each), their accept bar, when and how they agreed | `$YMIR_HOME/state/voice/identity/people/<id>.json`, mode 0600 | the sound itself, ever |
| a log line per change (enrolled, renamed, forgotten) | `events.jsonl` beside it, no print in it | the transcript's audio |
| the meeting's words, labels and times | `$YMIR_HOME/state/meetings/voice/<stamp>-<title>/` | any print, any sound |
| the last few anonymous prints of the room | `$YMIR_HOME/state/voice/live/`, 20 minutes at most, wiped when the engine starts | |

The record refuses to live in the vault, and nothing here reads it. Nothing of this is in the public repository.

## The rules it keeps

1. **Consent first.** There is no road that learns a voice by listening. Enrolling needs a stated consent, which is
   written into the profile.
2. **Unknown is an answer.** A name is spoken only when the best match is above that person's bar and clear of the next
   person. Two voices that sound alike give `unknown`.
3. **A stranger is never named.** Each person's bar is set above the nearest other known person at enrolment, and
   `voice-identity.sh calibrate` raises it above any set of strangers. No bar is ever below 0.50.
4. **Forgetting is immediate.** The profile is deleted, and the live room turns that person's turns anonymous.
5. **Voice and memory are separate.** A profile says who is talking. What the house knows about the person is a note in
   the well (`person` kind) and is theirs to ask about separately.

## By hand

```bash
bin/voice/voice-identity.sh status
bin/voice/voice-identity.sh enrol ada "Ada" ada1.wav ada2.wav --consent "said yes aloud on the call"
bin/voice/voice-identity.sh identify clip.wav
bin/voice/voice-identity.sh forget ada
bin/voice/voice-identity.sh proof /path/to/scratch
```

## The phone

The phone's meeting ear sends its sound to the heart (`POST /meeting/audio` on the voice toolbox, over the fleet's own
road) and gets labelled turns back from the same record. It has no list of its own, so a person forgotten on the heart
is not named by the next phone turn.

## How it works

1. **Gate.** Silero's detector decides speech or background (speech 94 to 98 % of windows; tunes, hiss, keyboard, bark,
   hum and three music demos at 2 % or less). With no detector on the machine, a lighter feature gate rejects what is plainly not a voice.
   It does not reject recorded music with a beat, and says which road decided.
2. **Print.** WeSpeaker ResNet34 (ONNX, CPU) makes one 256-number print per turn. A long turn is cut at silence, and an
   unbroken stretch with two voices is cut where the voice changes.
3. **Cluster.** Prints group into `Speaker N` (join at 0.75).
4. **Name.** The voice record names a cluster only when sure.

## Measured (2026-12-25, heimdall CPU, 40 synthetic Piper speakers, so cleaner than a bad microphone)

- Gate: speech recall 1.00 on 320 clips, 0 of 7 background clips and 0 of 4 recorded music demos accepted.
- Print: 136 ms median, 208 ms p95 on the CPU for a 3 s clip. The 150 ms target is for the card; this machine's
  onnxruntime has no CUDA road, so the card figure is not measured.
- Clusters at join 0.75: purity 0.95, 0.94 of a person's turns in one cluster.
- Records: 3 people enrolled, 0 of 148 held-out strangers named; the same test with no bar names all 148; a forgotten
  person is named 0 times.
- Meeting: a scripted 3-person meeting with a tune in the middle labels 6 of 6 turns and drops the tune, at 0.06 x real time.

These show the pipeline works and set the thresholds. They do not promise the same rates in a noisy room.

## Choices made until the Allfather says otherwise

1. Only people who agree are remembered by voice, the operator's own first.
2. The meeting record is written to the home and the live room both.
3. WeSpeaker, local ONNX, CPU (weights CC-BY-4.0, fetched and checksummed, never committed).
4. A reply to a named person is spoken to the room with their name first; "privately" holds it and does not speak it.

## Proof

`bin/voice/tests/test_voice_identity.py` (hermetic, 133 checks) · `bin/voice/tests/test_voice_identity_live.py` (real
models and Piper voices) · `bin/voice/identity-proof.py all <dir>`

## CHANGE LOG

- **2026-12-25** — Eindri (errand plan450-build): written with the feature, for plan 450.
