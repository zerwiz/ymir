## sessrumnir · unversioned · 2026-12-15 — Sessrúmnir's launcher asks for its own graphics answer

### Why
Plan 428: the policy is per app. The launcher records a GPU crash from its last log against Sessrúmnir only and honours YMIR_DESKTOP_DISABLE_GPU_SESSRUMNIR; on a hybrid machine it still starts in software, as before.

### Files
- `bin/desktop/sessrumnir-launch.sh`