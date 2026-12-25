---
section: core-install-run-operate
---
| Phone | **The phone's desktop door, and the pi key check** (`bin/host/termux-desktop.sh`, `bin/pi/pi-auth-check.sh`) | One `desktop` door on Termux routes start, stop, restart and status to `start-desktop` and `desktop-stop`, with both word orders linked; an unknown verb runs nothing. The key check names each pi provider's credential without printing it, and its probe tells a refused key (exit 5) from a gateway 503 (exit 6) | [docs/features/phone-desktop-and-pi-check.md](docs/features/phone-desktop-and-pi-check.md) |
