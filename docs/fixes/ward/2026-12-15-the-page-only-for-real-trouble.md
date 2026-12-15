# ward · 2026-12-15 — the page only for real trouble

The Nornir page on 2026-12-15 showed the same red rows on every machine. Each had a cause in
the ward or the healer rather than in the machine.

### What changed

| file | change |
|---|---|
| `bin/ward/contracts.d/20-house-units.sh` | A failed user unit is judged only when its `FragmentPath` belongs to the seat (`$HOME/.config/systemd/user`, `/etc`); distro units shipped under `/usr/lib/systemd/user` (Ubuntu's `update-notifier-crash.service`) are not house units. |
| `bin/ward/garmr.sh` | `arm_senses` creates `/var/log/ymir` mode 0755 and `/var/log/ymir/garmr` mode 2755 with the operator group (`chgrp -R` and `g+rX`), so the user-run judge can read `findings.jsonl` on a fresh install (one seat had the directory root-only 0700). |
| `bin/ward/garmr/rules.py` | A loopback-only listener (`127.x`, `::1`, `localhost`) is INFO instead of HIGH; an unknown non-loopback listener stays HIGH. The changing ephemeral ports are not a page (plan 430). |
| `tools/mill/systemd/garmr-hound.service`, `bin/ward/garmr/garmr-hound.service.example` | Add `CAP_SYS_PTRACE` to the capability bounding set and ambient set: without it `ss -p`, run as a capped root, could not read `/proc/<pid>/fd` of the operator's processes and every listener was recorded as `? (pid ?)`. |
| `bin/ward/security-audit.sh` | A tailnet port already checked through `tailscale serve` is not probed a second time from the `ss` pass; one audit run asks each door once. |
| `bin/ward/tests/test_contracts.sh`, `.agents/tests/garmr.test.sh` | Tests: a distro crash-report unit is ignored while a house unit stays red; a loopback listener is INFO while `0.0.0.0` stays HIGH. |

### Proof

```
bash .compliance/gates/check_platform.sh
bash bin/ward/tests/test_contracts.sh
PYTHONPATH=bin/ward/garmr python3 -c 'from rules import evaluate; ...'
```

`test_contracts.sh`: 14 passed, 0 failed. `check_platform.sh`: PASS.
