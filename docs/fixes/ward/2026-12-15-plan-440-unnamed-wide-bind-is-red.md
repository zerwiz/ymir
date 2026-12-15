# An unnamed wide bind is a red ward the same day (plan 440 item 4)

`security-audit.sh` used to report a listening port on every interface with no line in
`config/declared-ports.txt` as a MEDIUM finding. It is now HIGH, so the audit exits 1 and a new unnamed door is
red the same day; a port declared with a reason stays a named note. This closes the "new doors start closed"
half of P-0026/P-0028.

Proof: `bin/ward/tests/test_unnamed_wide_bind.sh`, in `bin/gates/checks.d/9379-plan-440-ports.sh`.

Eir also gains the `secrets-perms` surface (`bin/ward/secrets_perms.py`): a group/world-readable gate, home or
seat config file that carries a key-shaped value fails the surface; the scan names path and mode, never the
value (P-0183).
