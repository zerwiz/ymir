# Rödd is his voice

A line the operator speaks through Rödd reaches an arm holder, or a worker's pane, as his own word. It carries the
same authority as his terminal or Telegram. The answer goes back to Rödd's room.

## What you see

- The arm holder's wake list shows `[from the Allfather, by voice through Rödd]` in front of the line, and a
  `HIS_WORD:` sentence under it.
- A line that only claims to be Rödd is shown as an agent's, or as `unproven claim of the voice (not his word)`.

## How it is proven

A stamp is only text, so the voice seat signs each line it speaks (`bin/voice/voice_word.py`, an ssh signature).

- The private key is made on the voice seat at her first line, in `~/.config/ymir/voice-word/`. It never leaves it.
- The public half is added to the home, in `hodd/identity/voice-signers`, so every machine can check a line.
- The wake drain checks the signature again when the holder reads the line. A proof works once, for one line.

To enroll a voice seat by hand: `python3 bin/voice/voice_word.py enroll`

## Limits

- A process running as the same user **on the voice seat** could read the key and sign. This stops a claim, not a
  deliberate forgery by a hostile process there.
- Another machine accepts her lines only after its home has the voice seat's public key, and its runtime has this
  change.

## Proof

`bin/voice/tests/test_voice_word.sh`

## CHANGE LOG

- **2026-12-14** — kvasir (errand rodd-is-his-voice): written with the feature, at the Allfather's word through Rödd.
