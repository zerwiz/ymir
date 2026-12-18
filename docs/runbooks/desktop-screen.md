# Runbook — the screen door: driving Omarchy (Hyprland) and Ubuntu (GNOME Wayland / X11)

One door, `bin/desktop/screen.sh`, over three backends, so an agent or a person drives a desk on
either OS with the same verbs. The backend is probed, never assumed.

| Backend | Desk that answers | What the door uses |
|---|---|---|
| `hyprland` | Omarchy (Hyprland answers `hyprctl`) | `hypr.sh` · `grim` · `wl-input.sh` |
| `gnome` | Ubuntu (GNOME on Wayland, `org.gnome.Shell` on the bus) | `gnome.sh` · `wl-input.sh` |
| `x11` | Ubuntu (Xorg, `DISPLAY` set) | `x11.sh` |

## Quick start

```bash
bin/desktop/screen.sh backend                  # hyprland | gnome | x11 | none
bin/desktop/screen.sh doctor                   # what works here, what is missing, and why
bin/desktop/screen.sh windows                  # every window (hypr: windows, gnome/x11: list)
bin/desktop/screen.sh shot --out /tmp/s.png    # full-screen capture
bin/desktop/screen.sh open /path/to/file.pdf   # open it in the live session
bin/desktop/screen.sh notify "done"
bin/desktop/screen.sh type "hello"             # into the focused window, no newline
bin/desktop/screen.sh key ctrl+v
bin/desktop/screen.sh click 400 300 [--right] [--double]
bin/desktop/screen.sh scroll -3
```

`YMIR_SCREEN_BACKEND=hyprland|gnome|x11|none` overrides the probe (tests, or a seat with two).

## What each backend can do

| Verb | Hyprland (Omarchy) | GNOME Wayland (Ubuntu) | X11 (Ubuntu Xorg) |
|---|---|---|---|
| `doctor` | dialect + version + grim | capability table | capability table |
| `windows` / `list` | `hypr.sh windows` | refused: no client window API | `xdotool search` |
| `find` / `active` / `focus` / `back` | `hypr.sh` | refused by name | `xdotool` (focus takes a query or id) |
| `shot` | `grim` (full screen) | `org.gnome.Shell.Screenshot` | `maim` or `import` |
| `type` / `paste` / `key` | `hypr.sh type` / `wl-input.sh` | `wl-input.sh` (`ydotool`) | `xdotool` / `xclip` |
| `click` / `scroll` | `wl-input.sh` | `wl-input.sh` | `xdotool` |
| `open` | `xdg-open` | session env + `xdg-open` | `xdg-open` |
| `notify` | `hypr.sh notify` | `org.freedesktop.Notifications` | `notify-send` |
| `monitors` | `hypr.sh monitors` | Mutter DisplayConfig (raw) | `xrandr` |
| `workspaces` / `workspace` | `hypr.sh` | refused | `wmctrl` |
| `move` | `hypr.sh` | refused | `wmctrl -i -r <id> -t <n>` (resolves the query) |

On GNOME Wayland the client window list, focus and workspaces do not exist — GNOME turns
`org.gnome.Shell.Eval` off, so no process may enumerate or focus native Wayland windows. The door
says so (exit 3) instead of guessing. Screenshots, opening files, notifications and — with
`ydotool` — input do work.

## Over ssh, or on a seat with no env

`bin/desktop/session-env.sh` resolves the seat's own graphical session from uid: the runtime dir
(`/run/user/<uid>`), the `wayland-<n>` socket, the session bus (`<runtime>/bus`), the mutter
XWayland cookie, `DISPLAY`, and `HYPRLAND_INSTANCE_SIGNATURE` from `systemctl --user show-environment`
(or the Hyprland socket under `<runtime>/hypr/*/.socket.sock`).

```bash
bin/desktop/session-env.sh show                       # one TOON row
bin/desktop/session-env.sh env                        # export lines for a shell
ssh <seat> 'eval "$(bin/desktop/session-env.sh env)"; bin/desktop/screen.sh shot --out /tmp/s.png'
```

`screen.sh`, `hypr.sh`, `gnome.sh`, `x11.sh` and `wl-input.sh` call the resolver themselves in
their own shell (never only in a probe subshell), so a remote door needs no env to be set.

## Seating the Ubuntu packages (one time, needs root)

X11, or the GNOME Wayland capabilities that need a tool, name the package when missing (exit 3):

```bash
sudo apt install xdotool xclip wmctrl maim x11-xserver-utils libnotify-bin   # X11 seat
sudo apt install ydotool wl-clipboard libglib2.0-bin xdg-utils               # GNOME Wayland input + bus tools
```

`ydotool` writes to `/dev/uinput` and runs `ydotoold` for the seat; on Ubuntu seat that with a udev
rule (or `sudo ydotoold &` once). Ubuntu's `ydotool` 0.1.8 takes key names and numeric buttons and
has no wheel command; 1.0.x takes raw keycodes, hex buttons, `--absolute` and `mousemove --wheel`.
`wl-input.sh` detects the generation and speaks each CLI; without `ydotool` the door refuses
`type/paste/key/click` naming it, and on 0.1.8 `scroll` refuses naming 1.0.x. It never types into
nothing.

`gdbus` (from `libglib2.0-bin`) is what talks to the GNOME session bus; `xdg-open` (`xdg-utils`)
opens files and URLs; `grim` (Wayland/Wayland wlroots; `apt install grim`) is the Hyprland shot.

## Provenance

Plan 455 (2026-12-18). Tests: `bin/desktop/tests/test_screen_suite.sh` (stand-ins, no live display).
The Wayland keyboard/pointer door is `bin/desktop/wl-input.sh`; `bin/desktop/hypr.sh` remains the
Hyprland-dialect door, and `screen.sh` routes to it.

## CHANGE LOG

- **2026-12-18** — created with the screen door (plan 455): one door over Hyprland, GNOME Wayland and X11.
- **2026-12-18** — rework (PR 1303): the backend table is a real Markdown table (RULES/52), every door resolves its own session env including `HYPRLAND_INSTANCE_SIGNATURE` over ssh, and the `ydotool` 0.1.8/1.0.x CLI split is stated.
