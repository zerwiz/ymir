## agents · unversioned · 2026-12-14 — a wake filed between the drain and the ack is no longer lost

### Why
The breaker's wake dedupe counted every line still in the queue, including lines the last drain had already shown. The
coming ack removes those lines. A wake with the same words, filed between the drain and the ack, was skipped and then
had no line left.

### What changed
- `bin/agents/eindri-wake-lib.sh`: a wake is skipped only when the same words wait in the queue and no drain has shown
  them (the queue counted against `.wake-drained`).
- `.agents/tests/saga-wake-drain-classes.test.sh`: proves one wake while unshown, a second after the drain, and that it
  survives the ack. The multiset-ack case now writes its three copies straight to the queue.
- `bin/gates/checks.d/9330-loop-breakers.sh`: CI now runs the breaker door test and the wake drain test.
- `src/ymir_runtime/sessions/digest.py`: the second import of `breaker` is removed.
