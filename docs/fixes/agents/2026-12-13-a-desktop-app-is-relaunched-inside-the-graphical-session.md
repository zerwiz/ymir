## agents · 2026-12-13 · 2026-12-13 — a desktop app is relaunched inside the graphical session

### Why
Plan 421 part 6. On 2026-12-13 a desktop app relaunched by running its binary over a plain SSH tty crashed (SIGSEGV) one second after start: no display, no session bus, none of the desktop's environment. The contract topic for apps (.agents/assets/agents/contract/halls-and-apps.md) now says an agent relaunches a desktop app inside the graphical session (uwsm app -- <app> or hyprctl dispatch exec), never over a plain SSH tty, and never an app the operator is using without his word. Added text only, so no contract-history copy; the topic's CHANGE LOG records it. bin/seat/contract-coverage.sh stays whole.

### Files
- `.agents/assets/agents/contract/halls-and-apps.md`