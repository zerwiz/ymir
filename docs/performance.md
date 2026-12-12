# Performance: what each Ymir app holds and burns

Plan 409 §5 (the lean house) measures every app once, fixes its waste, and leaves a budget behind. Each app keeps its
measured numbers, with the date, in its own page under `docs/performance/<app>.md`, so two apps measured on two
branches never meet in one file. The budget lines live where the unit is declared (`config/units.yaml`, or the app's
`app.yaml`), and the box watch's memory ledger rings when an app passes its own (`docs/features/the-lean-house.md`).

How an app is measured:

1. **Idle**: 10 minutes with nobody using it; memory, swap and CPU every minute.
2. **In use**: driven through its main page or command; the same numbers.
3. **A leak hunt by language**: tracemalloc for Python, heap snapshots over DevTools for Node and Electron, pprof for Go.
4. **The house's known wastes**: polling while nobody looks, a thread or process per small task, re-reading a file that
   only grows, asking a dead road, a queue or list that only grows, a window left open.
5. **A budget** at the new idle value plus headroom, and a **budget test** in CI.

Apps in other repositories (Gimlé, Bilskirnir, the plane, Smíðja and the rest) keep their own `docs/performance.md`.

## CHANGE LOG

- **2026-12-12** — opened by the lean-house round (plan 409 §5).
