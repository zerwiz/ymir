---
name: ymir
description: >-
  Operating the Ymir host itself. Load the asset a task needs: self-update
  (Brokk + every Eindri-home via /updateymir), Omarchy-native desktop operation
  (Hyprland, shell/bar, monitors, window rules, placement, GPU/Wayland, any
  ~/.config file), and the Þjazi terminal backend (herdr/tmux selection,
  protocol floors, panes, presentation spaces). One skill for the machine.
allowed-tools: read,write,bash,glob,grep
user-invocable: true
metadata:
  internal: true
---

# ymir-host — host ops — self-update, Omarchy desktop, Þjazi backend

One skill for running the machine Ymir lives on. Read the row the task needs,
then the asset it points to.

```
assets[6]{path,load_when}:
  "assets/update.md","self-update Brokk + every Eindri-home (updateymir / /updateymir)"
  "assets/install.md","install/plan this host: read the computed plan, choose the home, know which root holds what"
  "assets/omarchy.md","Omarchy host: Hyprland, shell/bar, monitors, placement, GPU, ~/.config"
  "assets/thjazi.md","the terminal backend: herdr/tmux, protocol floors, panes, spaces"
  "assets/runbooks.md","operator runbooks: models · agents · Tailscale sync · updates/migrations · secrets/Hodd"
  "assets/desktop.md","the Electron desktop shell (Hlidskjalf/Smíðja): single instance, one window, auth, recovery"
```

A change that adds a host capability adds a row here, not a new skill.

Rule 06 governs the record: a document (a rule, a skill, a plan) shows the latest
text in its body and keeps its history in a CHANGE LOG at the end; the data logs (the
Runes ledger, `$YMIR_HOME/hodd/docs/append-only-log.md`, the fix notes, event streams)
are appended to, never rewritten — and a move must carry every one of them plus the hoard.
Law: `RULES/06-append-only.md`.

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-12-06** — the counsellor seat, at the Allfather's word (RULES/06 rewritten): the Rule 06 paragraph now splits documents (edited in place, CHANGE LOG) from data logs (append-only). Was: "the rules are appended to, never rewritten".
