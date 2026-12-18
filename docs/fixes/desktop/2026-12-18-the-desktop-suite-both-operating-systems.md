# desktop · 2026-12-18 — the desktop suite for both operating systems (Omarchy + Ubuntu)

**Component:** desktop · **Plan:** 455

## What was missing

The house could drive a screen on Omarchy (Hyprland) only (`bin/desktop/hypr.sh`). An Ubuntu seat —
GNOME on Wayland — had no door: no window list, no screenshot, no typed keys, no notification.
The home's `drive-screen` skill's Linux backend is X11-only and refuses Wayland by name.

## The change

- `bin/desktop/session-env.sh` — resolves the seat's own graphical session (runtime dir, wayland
  socket, session bus, mutter XWayland cookie, DISPLAY and HYPRLAND_INSTANCE_SIGNATURE from
  `systemctl --user show-environment` or the Hyprland runtime socket), so the door works over ssh;
  every door resolves it in its own shell, never only in a probe subshell.
- `bin/desktop/wl-input.sh` — Wayland keyboard/pointer input through `ydotool` + `wl-clipboard`;
  speaks the real 0.1.8 CLI (key names, numeric buttons) and 1.0.x CLI (keycodes, hex buttons,
  `--absolute`, `mousemove --wheel`), and refuses `scroll` on 0.1.8 naming 1.0.x; refuses naming
  the missing package instead of a silent no-op.
- `bin/desktop/gnome.sh` — the GNOME Wayland door: `doctor`, `shot` (org.gnome.Shell.Screenshot),
  `notify` (org.freedesktop.Notifications), `open` (session xdg-open), `monitors` (raw
  org.gnome.Mutter.DisplayConfig, not truncated), input via `wl-input.sh`; window list/focus/workspaces
  refuse by name (GNOME Wayland exposes no client window API).
- `bin/desktop/x11.sh` — the Xorg door: xdotool, xclip, wmctrl, maim/import (default root window,
  no `maim -x`), notify-send, xrandr; `focus` and `move` resolve a window query to one id.
- `bin/desktop/screen.sh` — one door: `backend` probe (Hyprland → GNOME Wayland → X11 → none) and
  the shared verbs, routing to `hypr.sh`, `gnome.sh` or `x11.sh`; Hyprland `shot` via `grim`, `open`
  via xdg-open, input via wl-input.
- Docs: `docs/runbooks/desktop-screen.md`, `docs/features/the-screen-door.md`.

## Test

`bin/desktop/tests/test_screen_suite.sh` — 76 checks with recording stand-ins and no live display:
help, session-env (including HYPRLAND_INSTANCE_SIGNATURE), ydotool 0.1.8 and 1.0.x input, GNOME
doctor/shot/notify/open/monitors and its refusals, X11 list/find/focus/move/back/shot/input/
workspaces/monitors and its missing-tool and ssh-env refusals, the screen door's probe/override/
routing/refusals, and Hyprland routing with the recorded fake hyprctl. It runs in the gate
`screen-suite` (`bin/gates/checks.d/9387-screen-suite.sh`).
`python3 bin/gates/help-line.py --check` — 947 judged, 0 lacking.
