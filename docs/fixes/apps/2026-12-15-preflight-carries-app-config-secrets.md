## apps · unversioned · 2026-12-15 — preflight carries the app config secrets its --check needs

### Why
Hvergelmir's `install.sh --check` needs the two DNA tokens its real config `.env` carries. The
throwaway preflight profile pointed XDG_CONFIG_HOME at an empty temp directory, so the check
refused every real update with "DNA_CLIENT_TOKEN is not set".

### What changed
- `bin/apps/apps.py`: `_throwaway_env` copies the app's real config files (mode preserved) into the
  throwaway config directory before the check runs; the temp profile is still removed in `finally`.
- `bin/apps/tests/test_apps_preflight.sh` covers a service app whose check needs its config `.env`.

### Proving it
`bash bin/apps/tests/test_apps_preflight.sh`.

## CHANGE LOG

- 2026-12-15 — fix-candidate-2026-12-15: the throwaway profile carries the app's real config secrets.
