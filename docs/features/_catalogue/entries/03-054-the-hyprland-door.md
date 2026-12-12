---
section: surfaces-what-you-look-at
---
| Desktop | **The Hyprland door** | `bin/desktop/hypr.sh` lists windows (`windows`), finds, focuses, types into and moves them (`find`, `focus`, `type`, `move`), switches desktops (`workspace`), checks and reloads the config, naming the broken file and line (`config check`, `config reload`), and sets options (`set`) — in whichever dialect the session speaks (Lua on 0.56, classic before). `type` refuses during a call and types nothing unless focus landed; a ward keeps every Hyprland act in `display-lib.sh` | [docs/features/the-hyprland-door.md](docs/features/the-hyprland-door.md) |

## CHANGE LOG

- 2026-11-20 — review-mend: added missing heading for #853
- **2026-12-11** — council fix-first 10: the row names the verbs the door has.
