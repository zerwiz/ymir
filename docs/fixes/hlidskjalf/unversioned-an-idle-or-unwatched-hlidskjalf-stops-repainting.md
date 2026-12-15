## hlidskjalf · unversioned · 2026-12-15 — An idle or unwatched Hlidskjalf stops repainting

### Why
The GPU process and renderer used about a core on an untouched view: a full-window canvas at display rate, endless CSS animations, and polls that never slowed. A new src/services/rest.ts rests decoration when the window is hidden, unfocused or untouched for 30 s, slows polls six times and batches the stream when it is hidden or unfocused.

### Files
- `apps/hlidskjalf/src/services/rest.ts`
- `apps/hlidskjalf/src/services/stream.ts`
- `apps/hlidskjalf/src/styles/global.css`
- `apps/hlidskjalf/tests/rest.test.ts`
- the shared hearth `ember.js` (Hlidskjalf is its one reader): 30 frames a second at the same pace, stopped while the page is hidden or wears `data-ymir-rest`
- `apps/hlidskjalf/src/app/App.tsx`, `components/{FleetViews,SoakHealth,Ward}.tsx`, `gates/{Cron,Projects,Runtime}.tsx` — their polls rest with the window
