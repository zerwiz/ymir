# APKs build in a box on a build host, and the heart refuses Gradle

**Date:** 2026-12-25 · **Component:** utgard · **Found by:** plan 462 (P2, P3 and the heart's resource guard)

## What broke

- On 2026-12-16 two Android Gradle builds ran side by side on the heart. The heart has 11 GiB, and its fleet row says
  `builds: false`. The builds pinned the terminal server's memory and drove the load to 25–32. Nothing read the fleet
  row before Gradle started.
- There was no road to build an APK on a build host and bring it home. `utgard-remote.sh` runs a command. It does not
  harvest, verify a checksum, keep one build at a time, or prove a run's own leftovers empty.
- `--isolation microvm` refused outright on a host with no `/dev/kvm`. This was true even when gVisor, which needs no
  KVM, was registered.

## The fix

- **`bin/forge/utgard-apk.sh`** builds one APK in one named, labelled box (`utgard-<run>`, `utgard.run=<run>`,
  `utgard.kind=apk`), capped at 6 GB and 4 CPUs, with JDK 17 and the Android SDK downloaded inside the box. It allows
  one APK build per host at a time. It copies the APK, its sha256 and the build log home and verifies the checksum on
  both ends. Then it deletes the box, its temp folder and the image (only when it pulled the image), by name. The
  cleanup proof is scoped to the run's label and must print nothing, or the run exits 4. It never uses a prune or a
  blind sweep.
- **No private value reaches the host.** There is no signing key (the build uses the debug key). `--prop` values travel
  over stdin into the box, never as an argument or a file on the host. A shared host gets a neutral `.invalid` address.
- **`bin/forge/heavy-build-guard.sh`** is wired into `claude-pretool.sh`. It refuses Gradle, Tauri and Next builds on a
  `builds: false` machine and names the far road. On a build host it requires a lane (`heavy-slot`). Its `run` also
  requires 4 GiB of headroom. A usage slip exits 64, never 2, because 2 would block the whole hall. A heredoc body is
  not read as a command.
- **`utgard-lib.sh`:** with no KVM, Kata is refused and a registered `runsc` is used. The door names it gVisor, and the
  box records `isolation=gvisor`.
- **Three faults found on the real runs, all fixed:**
  - `exec > >(tee …)` held the ssh session open about 16 minutes after a failed build. A plain pipe replaced it.
  - A control socket under a long TMPDIR passed the 108-byte Unix socket limit, and every ssh call failed with 255. The
    socket now lives in `$XDG_RUNTIME_DIR`.
  - Over the shared connection, the stdin-fed build session never closed after the box's bash exited, and the door
    hung with a finished APK inside. The build stream now has its own connection. Every other call shares one, and a
    dropped call is retried up to three times.

## Test

- `bin/forge/tests/test_utgard_apk.sh` (27 checks, a fake ssh and scp).
- `bin/forge/tests/test_heavy_build_guard.sh` (31 checks, a fake registry and meminfo, the governor off).
- `tests/test_utgard_laws.sh` (35, with 5 new checks for the no-KVM gVisor path).
- On the real build host: Rödd `android-0.3.0` and Bilskirnir `android-0.1.0` were built, harvested and verified, and
  each cleanup proof printed nothing.

## Not done

- **The APKs carry a placeholder address** (`https://<app>.invalid/`). The sender ruled that the operator's page
  addresses never go to the shared host. These APKs prove the road. They are not releases. A release with the real
  address is built where that address lives (heimdall, per the home's runbook), or the apps learn to take the address
  at runtime.
- Only Claude's seam calls the heavy-build guard. Pi's tool-call seam and `.codex/hooks.json` do not yet.
- Plan 462 P4 (the roster box on the build host) is not built here.
