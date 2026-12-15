# Gimlé's Google road sends Remote-Groups, and a gate user starts disabled (plan 440, P-0187/P-0184)

The change lives in `zerwiz/gimle` on branch `eindri/fix-plan-440`:

- `systems/login/oidc_bridge.py` reads gate groups from Authelia's `users_database.yml` (block and inline list
  forms) and sends `Remote-Groups` on the Google forward-auth answer; a disabled gate user is not admitted.
- `bin/gimle-gate-user` adds a user with `disabled: true`; `--enable` needs `--proof`.
- Tests: `systems/login/test_gate_groups.py`, `systems/login/test_gate_user.py`.

An interim per-app group map on an app edge can be dropped once the bridge is deployed.
