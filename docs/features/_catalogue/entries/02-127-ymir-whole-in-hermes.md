---
section: agents-work-collaboration
---
| Agents | **Ymir whole in Hermes** (`ymir hermes seat` · `ymir doctor hermes` · `ymir wait-worker`, verbs of the npm `ymir` command, `bin/engine/ymir.js`; the `bin/ymir` shim has `doctor` only) | Hermes is seated from the **pin**, never a working tree, and an update moves it. The seat corrects only the entries it owns (a side ledger, `~/.hermes/.ymir-owned.json`) and reports every other one `operator-owned`. `--check` compares **values**, and `--dry-run` shows the diff first. The release's skills shelf loads in every cwd, and the first-turn digest arrives in every cwd. `doctor` makes one real call per owned door and exits 0 only when all of them answer. A finished herdr worker wakes the session that sent it as a **turn**, through a supervised systemd unit | [docs/features/ymir-whole-in-hermes.md](docs/features/ymir-whole-in-hermes.md) |

See docs/features/ymir-whole-in-hermes.md

## CHANGE LOG

- **2026-11-18** — written with the change it describes (plan 317 slices 1–9).
- **2026-12-11** — council fix-first 10: the row says which `ymir` carries these verbs.
