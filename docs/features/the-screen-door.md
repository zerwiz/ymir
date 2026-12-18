# The screen door — one command for Omarchy and Ubuntu

## What it is

`bin/desktop/screen.sh` drives the screen on either desktop the house seats: **Omarchy** (Hyprland)
and **Ubuntu** (GNOME on Wayland, or Xorg). Same verbs on both; the backend is probed, never
assumed.

| Backend | What answers | The door it routes to |
|---|---|---|
| `hyprland` | `hyprctl` (Omarchy / Hyprland) | `bin/desktop/hypr.sh` + `grim` + `wl-input.sh` |
| `gnome` | GNOME on Wayland (`org.gnome.Shell` on the session bus) | `bin/desktop/gnome.sh` + `wl-input.sh` |
| `x11` | an Xorg session (`DISPLAY` set) | `bin/desktop/x11.sh` |
| `none` | nothing to drive | refuses, exit 3, naming what it looked for |

## What you need

- On Omarchy: Hyprland (and `grim` for `shot`; `wtype` for typing through `hypr.sh`; `ydotool`
  for `click`/`scroll`/`paste`/`key`).
- On Ubuntu GNOME Wayland: `gdbus` (`libglib2.0-bin`), `xdg-open` (`xdg-utils`), and for keyboard
  and pointer input `ydotool` + `wl-clipboard`, with `/dev/uinput` seated once (root). `scroll`
  needs `ydotool` 1.0.x (0.1.8 has no wheel input); input otherwise adapts to either generation.
- On Ubuntu X11: `xdotool`, `xclip`, `wmctrl`, `maim` (or ImageMagick `import`), `xrandr`,
  `notify-send`.
- Over ssh, nothing: `bin/desktop/session-env.sh` resolves the seat's own graphical session.

Missing tools are refused by name (`exit 3`), never a silent no-op.

## The commands

```bash
bin/desktop/screen.sh backend                 # hyprland | gnome | x11 | none
bin/desktop/screen.sh doctor                  # what works here, what is missing, and why
bin/desktop/screen.sh windows [--json]        # every window
bin/desktop/screen.sh find <query> [--class|--title|--pid]
bin/desktop/screen.sh active · focus <query> · back
bin/desktop/screen.sh shot --out /tmp/s.png   # full-screen capture
bin/desktop/screen.sh type "<text>"           # into the focused window, no newline
bin/desktop/screen.sh paste "<text>" · key <chord>
bin/desktop/screen.sh click <x> <y> [--right] [--double] · scroll <amount>
bin/desktop/screen.sh open <file|url>         # open in the live session
bin/desktop/screen.sh notify "<text>" [--ms N]
bin/desktop/screen.sh monitors · workspaces · workspace <n>
bin/desktop/screen.sh move <query> --workspace n   # hyprland and x11; --monitor role is hyprland only
```

`YMIR_SCREEN_BACKEND=hyprland|gnome|x11|none` overrides the probe (tests, or a seat with two).

## What GNOME Wayland cannot do

GNOME Wayland gives a client no window list, no focus control and no workspaces (it turns
`org.gnome.Shell.Eval` off), so `windows`/`list`, `find`, `active`, `focus`, `back` and
`workspaces` refuse by name on that backend. `shot`, `open`, `notify`, `monitors` and — with
`ydotool` — `type`, `paste`, `key`, `click`, `scroll` work.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | done |
| 1 | a fault: the tool refused, or the call did not succeed |
| 2 | usage |
| 3 | refused: no such session here, or the tool this verb needs is missing (named) |
| 4 | no match (find) |

## See also

`docs/runbooks/desktop-screen.md` (the full table, the apt packages, the ssh recipe) ·
`docs/features/the-hyprland-door.md` (the Hyprland-dialect door underneath).

## CHANGE LOG

- **2026-12-18** — the screen door for Omarchy and Ubuntu (plan 455): `bin/desktop/screen.sh` over `hypr.sh`, `gnome.sh`, `x11.sh`, `session-env.sh`, `wl-input.sh`.
- **2026-12-18** — rework (PR 1303): `focus` and `move` resolve a query on X11 too; `scroll` needs `ydotool` 1.0.x and `wl-input.sh` speaks both 0.1.8 and 1.0.x; the door and every backend resolve session env themselves over ssh.
