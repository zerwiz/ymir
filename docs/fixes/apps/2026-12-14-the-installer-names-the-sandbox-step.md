# The app installer names the one step Electron's sandbox needs

**What was wrong.** Ubuntu refuses a user namespace to a program without an AppArmor profile. An installed Electron
app then died at start, and `apps.sh` had reported it as installed.

**What changed.** Where the system refuses it, `bin/apps/apps.py` renders one profile for every installed app and
release, and the install or update line prints the command that puts it in place. It needs root, so a person runs it.

**Proof.** `python3 bin/apps/tests/test_sandbox_step.py`.
