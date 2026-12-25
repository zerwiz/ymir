#!/usr/bin/env bash
# heavy-build-guard — Gradle, Tauri and Next builds are refused on a builds:false machine and need a lane on a build host (plan 462).
gate heavy-build-guard "a heavy build is refused on a machine that does not build, and runs only in a lane with headroom on one that does" \
     bash "$ROOT/bin/forge/tests/test_heavy_build_guard.sh"
