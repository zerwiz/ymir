## runtime · unversioned · 2026-12-15 — The graphics policy is per app

### Why
One app's GPU crash put every Electron app on the machine into software rendering. graphics_policy takes the app: its own YMIR_DESKTOP_DISABLE_GPU_<APP>, then the machine-wide value, then that app's own crash record. An app killed whole is not counted as a GPU crash, and electron.sh stop now ends the main process first, which also stops the SIGTRAP dump a group kill causes.

### Files
- `bin/host/graphics-lib.sh`
- `scripts/electron.sh`
- `bin/desktop/sessrumnir-launch.sh`
- `.agents/tests/graphics-policy.test.sh`