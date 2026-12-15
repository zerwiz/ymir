# voice · 2026-12-15 — piper-serve imports on the heart's older Python

`bin/gates/checks.d/0266-house-names.sh` failed on the heart's proof of main: the test loads
`bin/voice/piper-serve.py` with a stub `numpy`, and on Python versions that evaluate annotations
at definition time (`to_24k(audio: np.ndarray, ...)`) the stub has no `ndarray`. On the newer
Python on another seat the test passed, so the failure only appeared on the heart.

### What changed

| file | change |
|---|---|
| `bin/voice/piper-serve.py` | Added `from __future__ import annotations` after the module docstring so annotations are not evaluated at import time. |

### Proof

```
bash bin/voice/tests/test_house_names.sh
```

Passed on the forge (and the same test passes on the heart's Python after the pin carries this
change).
