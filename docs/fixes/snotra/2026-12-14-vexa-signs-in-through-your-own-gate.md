# Vexa signs in through the sign-in gate the house already uses

**What was wrong.** A local Vexa sent the browser to the issuer's own chooser page, a sign-in the
operator does not use. A session already open at the house's gate counted for nothing.

**What changed.** `vexa-local.sh render --sign-in-connector <id>` names one connector at the issuer.
Vexa's page then starts the sign-in by itself and asks for that connector, once a minute at most per
tab, so a failed sign-in shows the card instead of looping. `up` can now re-apply a changed patch on
an install that already carries the earlier one.

**Proof.** `systems/snotra/tests/test_vexa_local.sh` (the connector reaches `.env` and compose, is
kept by a later render, and a quote is refused). The patched web page builds. The gate side is the
suite's own connector and its test.
