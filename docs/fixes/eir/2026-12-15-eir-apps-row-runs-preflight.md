# Eir's apps row runs the preflight and the AppArmor check every night

**What was wrong.** Eir's `apps` surface only asked each app's `install.sh --check`; a release that built and
checked green while its real window could not start (a refused user namespace, a missing AppArmor profile, a
GPU flag or an undownloaded runtime) still read as healthy until the operator opened it.

**What changed.** `bin/agents/eir-doctor.sh`'s `s_apps` runs `apps.sh check`, `apps.sh preflight --all` and
`apps.sh apparmor --check`; its detail line reports non-ok preflight rows and a red AppArmor row. Its mend
still installs defaults and now renders the AppArmor profile for the one-time sudo step.

**Proof.** `bash bin/apps/tests/test_apps_preflight.sh`; `bin/agents/eir-doctor.sh check` (the apps row).
