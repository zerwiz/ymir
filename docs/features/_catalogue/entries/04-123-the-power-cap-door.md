---
section: fleet-models
---
| The power-cap door | `bin/fleet/power-cap.sh` | A machine's CPU power limit (PL1 / PL2) is read, set from the value the home holds for it (`config/power-cap.yaml`) and kept at boot; Eir reports a limit that drifts, and the governor names the cap and the live watts when a box is hot; an AMD kernel with no limit file says so and exits 0 | [docs/features/the-power-cap-door.md](docs/features/the-power-cap-door.md) |

## CHANGE LOG

- **2026-12-14** — written with the door it describes (Eindri `sindri-finish-the-governor-powe-44e56cf7`, for the helm on heimdall).
