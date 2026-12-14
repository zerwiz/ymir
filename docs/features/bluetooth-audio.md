# Bluetooth audio — no Ymir app drops your headset into headset mode

A Bluetooth headset cannot play hi-fi sound and use its own microphone at the same time. When any app opens that
microphone, the headset switches to headset mode: mono, 16 kHz, the flat phone-call sound.

## What Ymir does

- Every Ymir recorder asks which microphone to use, and takes one that is not on Bluetooth while another exists.
- Hlidskjalf's voice gate does the same in the browser, and lets the microphone go when the question ends.
- A ward refuses any new recorder that takes "the default microphone".
- Eir watches the headset.

## The commands

```bash
bin/voice/mic-pick.sh --why      # which mic Ymir records from, and why
bin/voice/headset.sh check       # is the headset stuck, and who holds its mic
bin/voice/headset.sh fix         # put it back, when nothing records and no call is on
```

## Choosing the mic yourself

In your home, the file `voice.yaml` in the config folder:

```yaml
mic: auto            # or a source name from: pactl list short sources
```

`YMIR_MIC=<name>` does the same for one command.

## When the headset has no music profile at all

The system's Bluetooth service can hold a stale cache of the headset. `headset.sh check` says so. Removing the cache
needs `sudo`, so you run it yourself.

## Limits

- On a machine with no PipeWire or PulseAudio tools, every command says so and skips.
- In a browser that has not yet been allowed a microphone, the first question briefly opens the default one to learn
  the device names, then lets it go.

## CHANGE LOG

- 2026-12-14 — errand plans-346-361: page written with its change.
