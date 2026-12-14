# mimir's memory budget fits its working size

**Component:** runtime · **Date:** 2026-12-14 · **By:** the counsellor seat (the arm holder)

## What was wrong

`.agents/config/units.yaml` (read as `config/units.yaml`) gave `mimir` (the well bridge) a memory budget of 320 MB. Its working size is larger: measured on
one seat, 303 MB seconds after a restart, 380 MB forty minutes later, and then flat (383 MB, then 383 MB a minute
later). box-watch raised a HIGH "budget" alert for it day after day. That alert was noise, and it teaches every reader
to ignore budget alerts.

## What changed

The budget is 448 MB: the measured steady size, with headroom. The idle CPU budget is unchanged.

## Proof

`systemctl --user show mimir.service -p MemoryCurrent`, sampled after warm-up, holds near 383 MB. That is under 448,
so box-watch reads the unit inside its budget. A real leak still crosses 448 and is still named.

## CHANGE LOG

- **2026-12-14** — written by the counsellor seat (the arm holder).
