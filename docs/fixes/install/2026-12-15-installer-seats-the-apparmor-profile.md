# The installer ships and seats the one AppArmor profile

**What was wrong.** The installer had no step for the AppArmor profile Electron and bwrap need when
`apparmor_restrict_unprivileged_userns=1`; the only place it was rendered was an app update's message, after
the install had already flipped the release. The shipped profile covered only the apps home (P-0194).

**What changed.** `bin/engine/ymir-install.sh` gained `step_apparmor` (after `apps`). It reads
`apps.py apparmor` (the shipped `config/apparmor/ymir-apps` rendered with the real apps home, pin releases,
pin link and bwrap), seats it with non-interactive `sudo` when the profile is not already complete, and
otherwise reports a WARN with the exact one-time command. `--check` reports without writing. Where the
kernel does not restrict user namespaces it is a clean PASS. The Galdr installation asset's step table names
the step.

**Proof.** `python3 bin/apps/tests/test_sandbox_step.py` · `bash bin/apps/tests/test_apps_preflight.sh`.
