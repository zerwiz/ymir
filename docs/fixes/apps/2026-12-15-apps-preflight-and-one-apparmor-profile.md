# Apps preflight before install, and one AppArmor profile covering the pin and bwrap

**What was wrong.** An app was reported installed while its real window could not start: on Ubuntu,
`apparmor_restrict_unprivileged_userns=1` refuses Electron a user namespace, and the AppArmor profile that
lifts it covered only `~/.local/share/ymir-apps/*/releases/*`, not the pin's Electron under
`~/.local/share/ymir/releases/*`, and not `bwrap`, so shadow rooms could not be walled either (P-0194,
P-0102). The first user discovered the refusal, not the installer or Eir.

**What changed.**

- `bin/apps/apps.py` gained `preflight [<app>|--all]`: it starts the release's real runtime in a throwaway
  profile (`HOME` and the XDG dirs are temporary) and reports the first refusal by name — `runtime download`,
  `AppArmor`, `userns` or `GPU flags`. For a service app it runs the app's own `install.sh --check` in the
  throwaway profile.
- `install` and `update` run `preflight` on the new release before flipping; a refused probe leaves `current`
  unchanged and returns `red`, so the door never says installed on a release that cannot start.
- The shipped profile template `config/apparmor/ymir-apps` covers the apps home, the pin's releases, the pin
  link and `bwrap`. `apps.sh apparmor` renders it to `~/.config/ymir/apparmor-ymir-apps`; the installer's
  `apparmor` step seats it at `/etc/apparmor.d/ymir-apps` when non-interactive sudo is available, else names
  the one-time command. A seated profile that lacks the pin or bwrap is not accepted as seated.
- Eir's `apps` surface now runs `apps.sh preflight --all` and `apps.sh apparmor --check` beside
  `apps.sh check`, nightly.
- The guard is `bin/apps/tests/test_apps_preflight.sh` (with a fake blocked userns, refused bwrap, GPU refusal
  and missing runtime), run by gate `bin/gates/checks.d/9360-apps-preflight.sh`.

**Proof.** `bash bin/apps/tests/test_apps_preflight.sh` · `python3 bin/apps/tests/test_sandbox_step.py` ·
`python3 bin/apps/tests/test_apps.py`.

**Still needs the operator.** Seating the profile on a machine needs one sudo step, once:
`bin/apps/apps.sh apparmor` then the printed `sudo cp … && sudo apparmor_parser -r …` command.
