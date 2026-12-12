#!/usr/bin/env bash
# security-view — the security scan reads the ward's records, names each mend, and runs none (plan 259 §15.8).
gate security-view "the security scan is a view over the ward: severity, port or file, the mend command; never a second scanner" \
     bash "$ROOT/bin/ward/tests/test_security_view.sh"
