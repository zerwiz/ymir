---
section: core-install-run-operate
---
| Ward | **Scans** (`bin/ward/security-view.py` · Hlidskjalf's *Scans* gate) | Views over what the house already measures, one page per seat. *Security* reads the audit, Vörðr's report, the host watch, the box watch and the watchtower, and shows each finding with its severity, its file or port, and the command that mends it. *Repeated work* (`bin/records/loop-scan.py`) reads past sessions and errand reports and proposes work done by hand again and again as a room with its schedule and evidence, filed in the home through home-sync. *Malware* (`bin/ward/malware-check.py`) looks for miners, stealers and hijackers in processes, autostarts, cron, units, shell files and browser extensions, with a command to look closer, and removes nothing. Each source says whether it is live, cached (with its age), down (naming the road) or not set. It never mends anything itself | [Scans](docs/features/scans.md) |

## CHANGE LOG

- 2026-12-12 — added with the security scan (plan 259 §15.8).
- 2026-12-12 — the repeated-work scan added to the row.
- 2026-12-12 — the malware check added to the row.
