---
section: surfaces-what-you-look-at
---
| Desktop | **The screen door — one command for Omarchy and Ubuntu** | `bin/desktop/screen.sh` drives either desktop with the same verbs (`backend`, `doctor`, `windows`, `find`, `active`, `focus`, `shot`, `type`, `paste`, `key`, `click`, `scroll`, `open`, `notify`, `monitors`, `workspaces`, `workspace`, `move`). It probes the backend (Hyprland → GNOME Wayland → X11 → none) and routes to `hypr.sh`, `gnome.sh` or `x11.sh`; `bin/desktop/session-env.sh` resolves the seat's graphical session over ssh; `bin/desktop/wl-input.sh` is Wayland input through `ydotool`. On GNOME Wayland the window list/focus/workspaces refuse by name (no client window API); a missing tool is refused, named, never a silent no-op | [docs/features/the-screen-door.md](docs/features/the-screen-door.md) |


## CHANGE LOG

- 2026-12-18 — plan 455: the screen door for both operating systems (Omarchy + Ubuntu).
