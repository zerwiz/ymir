# The clients door lists and shows, and the home map names the register

**What was missing.** `bin/identity/clients.sh` could load, validate and check, but not show one client. The home
layout rule never named `clients.yaml`, and there was no feature page.

**What changed.** `list` (the same rows as `load`) and `show <id>`; the two register lines in `RULES/22`; the page
`docs/features/clients-register.md` and its catalogue row.

**Guard.** `bin/gates/tests/test_clients_door.sh`, run by the `clients-door` gate against a throwaway home.
