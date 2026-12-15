# Eir checks readable configs that carry a key-shaped value (plan 440 item 3, P-0183)

A new `secrets-perms` surface is in `config/surfaces.yaml` and `bin/agents/eir-doctor.sh` (`s_secrets-perms`,
`secrets_perms_detail`). Its scan covers the gate config, the home's config and secret shelves, and the seat's
agent config directories; any regular file with group or world read permission that contains a key-shaped string
fails the surface. It prints only the path and mode. Reported-only (`never`): the operator chmods it to 600.

`bin/agents/surfaces.py` accepts a hyphen in a surface name. Proof: `bin/agents/tests/test_secrets_perms.sh`,
run by `bin/gates/checks.d/9354-plan-440-secrets.sh`.
