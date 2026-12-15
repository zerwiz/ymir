# The wake queue raises once every 20 minutes

`raise_line()` in `src/ymir_runtime/watch.py` raised `signal: wake queue` on every change of the queue, so a busy
fleet woke the helm for each report. It now holds ordinary lines for a window and raises one wake carrying all of them.

- New knob `BROKK_WATCH_WAKE_BATCH_SECONDS`, default 1200 (20 minutes), 0 = raise at once as before. The environment
  wins; otherwise `<home>/config/watch.env` is read (example: `.agents/config/watch.env.example`), so every machine takes it
  from the home.
- While the window is open the queue keeps filling and the dedup hash is NOT advanced, so nothing is lost; the window
  opens at the first held line (`.wake-window`) and its end raises once.
- Raised at once: class `voice`, class `ask`, and a `notify … CRITICAL` page. `.wake-raised` remembers the lines
  already raised, so an old urgent line does not raise again. Reports, canaries, MEDIUM and HIGH notices wait.
- A queue that is drained closes the window; a queue that only shrank raises nothing.
- The cadence law's other brakes are untouched (`brake_line` still never brakes the queue signal).
- Also: `_SHA` and `_ONELINE` read a date such as `20261215` as a commit, so a judge's done raised a false
  `false-done — reported done with commit 20261215`. A YYYYMMDD run is no longer a sha. An all-digit run of other
  shapes still is: about 4 in 100 real 7-character abbreviations hold no a-f letter.
- Tests: `WakeBatchTest`, `ShaShapeTest` in `src/ymir_runtime/tests/test_watch.py`.

## CHANGE LOG

- **2026-12-15** — Sindri, at the operator's word: written with the change.
