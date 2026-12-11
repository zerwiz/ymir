# Himinbjörg — the watchtower

## What it is

Himinbjörg is the house's watcher. It probes every service and container on its machine, reads the tunnels and the
names they publish, and keeps an eye on the host. When something falls, it raises one alert, and only one, through
the house's notification road. What it measures is shown in the fleet's command hall (the Services panel, and the
tunnels in Doors). Its own small page stays on loopback, for the moment the hall itself is down.

## What you need

- Ymir installed, and a home (`$YMIR_HOME`) with the services register.
- The machine where the services run (the heart, by default).

## Do it

```bash
bin/apps/apps.sh install himinbjorg     # clone, build the first release, activate
bin/apps/apps.sh check himinbjorg       # its own check
systemctl --user enable --now himinbjorg.service
```

## Notes and limits

- It listens on loopback only. No tunnel may point at it.
- It reads records the house writes and never acts on a service.
- Its repository is `zerwiz/himinbjorg`; changes to the tower go there.

## CHANGE LOG

- 2026-12-11 added.
