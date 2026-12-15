## hlidskjalf · unversioned-2026-12-14 · 2026-12-14 — no Ymir recorder takes the default microphone, and a headset stuck in headset mode is named

### Why
plan 353: opening a Bluetooth headset mic drops the music into headset mode

### Files
- `bin/voice/mic-pick.sh`
- `bin/voice/headset.sh`
- `bin/gates/guards/mic-guard.sh`
- `apps/hlidskjalf/src/services/mic.ts`