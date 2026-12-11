# Landviði — one window over every machine

## What it is

Landviði is a desktop terminal for the fleet, built on Wave Terminal. It tiles terminals on every machine, the
house's own pages and small apps in one window, and runs herdr inside a block with its pictures intact. It lives in
its own repository (`zerwiz/landvidi`), carries Wave's whole history, and installs **beside** stock Wave: its own name,
folders, and its own helper folder (`~/.landvidi`) on every machine it connects to, so the two never touch each other.
It sends nothing to Wave's servers.

## What you need

- Ymir, and read access to `zerwiz/landvidi` (`gh` logged in): a seat downloads the release, it never builds it.
- A seat with a desktop session: it is a window.

## Do it

```bash
bin/apps/apps.sh install landvidi     # clone, fetch the release AppImage, check its sha256, seat the launcher
bin/apps/apps.sh check landvidi       # its own check
ymir-app landvidi                     # open it (or the Landviði icon)
bin/apps/apps.sh update landvidi      # the only road to a new version; Wave's own updater is off
```

## Notes and limits

- Settings are in `~/.config/landvidi`, data in `~/.local/share/landvidi`; stock Wave's folders are never read or
  written. `bin/apps/apps.sh remove landvidi --yes` keeps both.
- On a machine it connects to, its helper lives in `~/.landvidi`; stock Wave's `~/.waveterm` is left alone. The app's
  `uninstall.sh --remotes` removes `~/.landvidi` from every connected machine.
- No port beyond loopback; no tunnel. Its budget is in its `app.yaml` (600 MB, 2 % of one core at idle).
- The agent panel stays and takes custom OpenAI-compatible modes; Wave's own servers are never called.
- Kitty graphics work in a terminal block and through herdr. Kitty's own `kitten icat` needs
  `--use-window-size` until the pixel size reaches the pty.
- Changes to the app go to `zerwiz/landvidi`, by pull request.

## CHANGE LOG

- 2026-12-12 added, with the app's first release (plan 406).
